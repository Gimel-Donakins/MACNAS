const express = require('express');
const fs = require('fs').promises;
const path = require('path');
require('dotenv').config();

const app = express();
const port = process.env.PORT || 3000;

// Middleware
app.use(express.json());
app.use(express.static('public'));

// Storage for active access grants
const accessFile = '/tmp/nas_access.json';

// Initialize access storage
async function initializeAccess() {
    try {
        await fs.access(accessFile);
    } catch {
        await fs.writeFile(accessFile, JSON.stringify({ grants: {} }));
    }
}

// Helper functions
async function getAccessData() {
    try {
        const data = await fs.readFile(accessFile, 'utf8');
        return JSON.parse(data);
    } catch {
        return { grants: {} };
    }
}

async function saveAccessData(data) {
    await fs.writeFile(accessFile, JSON.stringify(data, null, 2));
}

async function updateSambaConfig() {
    try {
        const accessData = await getAccessData();
        const allowedIPs = Object.keys(accessData.grants);
        const hostsAllow = ['127.0.0.1', ...allowedIPs].join(', ');
        
        // Read current samba config
        const configPath = '/etc/samba/smb.conf';
        let config = await fs.readFile(configPath, 'utf8');
        
        // Update hosts allow line
        config = config.replace(
            /hosts allow = .*/,
            `hosts allow = ${hostsAllow}`
        );
        
        // Write back to config
        await fs.writeFile(configPath, config);
        
        // Reload samba
        const { exec } = require('child_process');
        exec('sudo systemctl reload smbd', (error) => {
            if (error) {
                console.error('Error reloading samba:', error);
            } else {
                console.log('Samba configuration updated');
            }
        });
        
    } catch (error) {
        console.error('Error updating Samba config:', error);
    }
}

// Clean up expired access grants
async function cleanupExpiredGrants() {
    const accessData = await getAccessData();
    const now = Date.now();
    let updated = false;
    
    for (const [ip, grant] of Object.entries(accessData.grants)) {
        if (grant.expiresAt < now) {
            delete accessData.grants[ip];
            updated = true;
            console.log(`Removed expired access for IP: ${ip}`);
        }
    }
    
    if (updated) {
        await saveAccessData(accessData);
        await updateSambaConfig();
    }
}

// Get client IP helper
function getClientIP(req) {
    return req.headers['x-forwarded-for']?.split(',')[0]?.trim() || 
           req.connection.remoteAddress || 
           req.socket.remoteAddress ||
           req.ip;
}

// API Routes

// Grant access endpoint
app.post('/api/grant-access', async (req, res) => {
    try {
        const { apiKey } = req.body;
        const clientIP = getClientIP(req);
        
        // Verify API key
        const validKeys = process.env.API_KEYS?.split(',') || [];
        if (!validKeys.includes(apiKey)) {
            return res.status(401).json({
                success: false,
                message: 'Invalid API key'
            });
        }
        
        // Clean up expired grants first
        await cleanupExpiredGrants();
        
        // Grant access for 14 hours
        const expiresAt = Date.now() + (14 * 60 * 60 * 1000);
        const accessData = await getAccessData();
        
        accessData.grants[clientIP] = {
            grantedAt: Date.now(),
            expiresAt: expiresAt,
            apiKey: apiKey
        };
        
        await saveAccessData(accessData);
        await updateSambaConfig();
        
        res.json({
            success: true,
            message: 'Access granted',
            ip: clientIP,
            expiresAt: new Date(expiresAt).toISOString(),
            expiresIn: '14 hours'
        });
        
        console.log(`Access granted to IP: ${clientIP} until ${new Date(expiresAt)}`);
        
    } catch (error) {
        console.error('Error granting access:', error);
        res.status(500).json({
            success: false,
            message: 'Internal server error'
        });
    }
});

// Check access status
app.get('/api/status', async (req, res) => {
    try {
        const clientIP = getClientIP(req);
        await cleanupExpiredGrants();
        
        const accessData = await getAccessData();
        const grant = accessData.grants[clientIP];
        
        if (grant) {
            res.json({
                success: true,
                hasAccess: true,
                ip: clientIP,
                expiresAt: new Date(grant.expiresAt).toISOString(),
                timeRemaining: Math.max(0, grant.expiresAt - Date.now())
            });
        } else {
            res.json({
                success: true,
                hasAccess: false,
                ip: clientIP
            });
        }
        
    } catch (error) {
        console.error('Error checking status:', error);
        res.status(500).json({
            success: false,
            message: 'Internal server error'
        });
    }
});

// Revoke access endpoint
app.post('/api/revoke-access', async (req, res) => {
    try {
        const { apiKey } = req.body;
        const clientIP = getClientIP(req);
        
        // Verify API key
        const validKeys = process.env.API_KEYS?.split(',') || [];
        if (!validKeys.includes(apiKey)) {
            return res.status(401).json({
                success: false,
                message: 'Invalid API key'
            });
        }
        
        const accessData = await getAccessData();
        
        if (accessData.grants[clientIP]) {
            delete accessData.grants[clientIP];
            await saveAccessData(accessData);
            await updateSambaConfig();
            
            res.json({
                success: true,
                message: 'Access revoked',
                ip: clientIP
            });
            
            console.log(`Access revoked for IP: ${clientIP}`);
        } else {
            res.json({
                success: true,
                message: 'No active access found',
                ip: clientIP
            });
        }
        
    } catch (error) {
        console.error('Error revoking access:', error);
        res.status(500).json({
            success: false,
            message: 'Internal server error'
        });
    }
});

// List all active grants (admin only)
app.get('/api/admin/grants', async (req, res) => {
    try {
        const { adminKey } = req.query;
        
        if (adminKey !== process.env.ADMIN_KEY) {
            return res.status(401).json({
                success: false,
                message: 'Invalid admin key'
            });
        }
        
        await cleanupExpiredGrants();
        const accessData = await getAccessData();
        
        res.json({
            success: true,
            grants: accessData.grants,
            count: Object.keys(accessData.grants).length
        });
        
    } catch (error) {
        console.error('Error fetching grants:', error);
        res.status(500).json({
            success: false,
            message: 'Internal server error'
        });
    }
});

// Health check
app.get('/health', (req, res) => {
    res.json({ status: 'OK', timestamp: new Date().toISOString() });
});

// Start server
async function startServer() {
    await initializeAccess();
    
    // Clean up expired grants every 30 minutes
    setInterval(cleanupExpiredGrants, 30 * 60 * 1000);
    
    app.listen(port, () => {
        console.log(`NAS Access API server running on port ${port}`);
        console.log(`Health check: http://localhost:${port}/health`);
    });
}

startServer().catch(console.error);