// Node.js SSE 后端示例
// 简单、安全、高性能的 SSE 服务器实现

const http = require('http');
const url = require('url');
const crypto = require('crypto');

class SSEServer {
    constructor() {
        this.clients = new Map(); // 存储连接的客户端
        this.messageQueue = []; // 消息队列
        this.maxClients = 1000; // 最大客户端数量
        this.heartbeatInterval = 30000; // 心跳间隔（30秒）
        
        // 启动心跳检测
        this.startHeartbeat();
    }
    
    // 创建 HTTP 服务器
    createServer() {
        const server = http.createServer((req, res) => {
            const parsedUrl = url.parse(req.url, true);
            const pathname = parsedUrl.pathname;
            
            // 设置 CORS 头部
            this.setCORSHeaders(res, req);
            
            // 处理预检请求
            if (req.method === 'OPTIONS') {
                res.writeHead(204);
                res.end();
                return;
            }
            
            // 路由处理
            if (pathname === '/api/sse' && req.method === 'GET') {
                this.handleSSE(req, res);
            } else if (pathname === '/api/broadcast' && req.method === 'POST') {
                this.handleBroadcast(req, res);
            } else if (pathname === '/health') {
                this.handleHealth(req, res);
            } else {
                res.writeHead(404, { 'Content-Type': 'application/json' });
                res.end(JSON.stringify({ error: 'Not Found' }));
            }
        });
        
        // 错误处理
        server.on('error', (err) => {
            console.error('Server error:', err);
        });
        
        // 客户端断开处理
        server.on('connection', (socket) => {
            socket.on('close', () => {
                this.cleanupClient(socket);
            });
        });
        
        return server;
    }
    
    // 设置 CORS 头部
    setCORSHeaders(res, req) {
        const origin = req.headers.origin || '*';
        res.setHeader('Access-Control-Allow-Origin', origin);
        res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
        res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization, Accept');
        res.setHeader('Access-Control-Allow-Credentials', 'true');
    }
    
    // 处理 SSE 连接
    handleSSE(req, res) {
        // 检查客户端数量限制
        if (this.clients.size >= this.maxClients) {
            res.writeHead(503, { 'Content-Type': 'application/json' });
            res.end(JSON.stringify({ error: 'Server busy, too many connections' }));
            return;
        }
        
        // 验证请求头
        const accept = req.headers.accept;
        if (!accept || !accept.includes('text/event-stream')) {
            res.writeHead(406, { 'Content-Type': 'application/json' });
            res.end(JSON.stringify({ error: 'Accept header must include text/event-stream' }));
            return;
        }
        
        // 生成客户端ID
        const clientId = this.generateClientId();
        
        // 设置 SSE 响应头
        res.writeHead(200, {
            'Content-Type': 'text/event-stream',
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'Pragma': 'no-cache',
            'Expires': '0',
            'Connection': 'keep-alive',
            'Access-Control-Allow-Origin': req.headers.origin || '*',
            'Access-Control-Allow-Credentials': 'true',
            'X-Accel-Buffering': 'no' // 告诉 Nginx 不要缓冲
        });
        
        // 发送初始连接消息
        this.sendSSEMessage(res, {
            type: 'connection',
            data: { clientId, timestamp: Date.now(), message: 'Connected successfully' }
        });
        
        // 存储客户端连接
        const client = {
            id: clientId,
            response: res,
            connectedAt: Date.now(),
            lastPing: Date.now(),
            ip: req.connection.remoteAddress || req.headers['x-forwarded-for'] || 'unknown'
        };
        
        this.clients.set(clientId, client);
        
        console.log(`Client ${clientId} connected from ${client.ip}. Total clients: ${this.clients.size}`);
        
        // 发送历史消息（如果有）
        this.sendQueuedMessages(res);
        
        // 客户端断开处理
        req.on('close', () => {
            this.clients.delete(clientId);
            console.log(`Client ${clientId} disconnected. Total clients: ${this.clients.size}`);
        });
        
        req.on('error', (err) => {
            console.error(`Client ${clientId} error:`, err);
            this.clients.delete(clientId);
        });
    }
    
    // 处理广播消息
    handleBroadcast(req, res) {
        let body = '';
        
        req.on('data', (chunk) => {
            body += chunk.toString();
        });
        
        req.on('end', () => {
            try {
                const message = JSON.parse(body);
                
                // 验证消息格式
                if (!message.type || !message.data) {
                    res.writeHead(400, { 'Content-Type': 'application/json' });
                    res.end(JSON.stringify({ error: 'Invalid message format' }));
                    return;
                }
                
                // 广播消息
                const messageWithTimestamp = {
                    ...message,
                    timestamp: Date.now(),
                    id: this.generateMessageId()
                };
                
                this.broadcast(messageWithTimestamp);
                
                // 添加到消息队列（保留最近100条）
                this.messageQueue.push(messageWithTimestamp);
                if (this.messageQueue.length > 100) {
                    this.messageQueue.shift();
                }
                
                res.writeHead(200, { 'Content-Type': 'application/json' });
                res.end(JSON.stringify({ 
                    success: true, 
                    clientsNotified: this.clients.size,
                    messageId: messageWithTimestamp.id
                }));
                
            } catch (err) {
                console.error('Broadcast error:', err);
                res.writeHead(400, { 'Content-Type': 'application/json' });
                res.end(JSON.stringify({ error: 'Invalid JSON' }));
            }
        });
    }
    
    // 健康检查
    handleHealth(req, res) {
        const health = {
            status: 'healthy',
            timestamp: Date.now(),
            clients: this.clients.size,
            uptime: process.uptime(),
            memory: process.memoryUsage()
        };
        
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify(health));
    }
    
    // 发送 SSE 消息
    sendSSEMessage(res, message) {
        try {
            const data = JSON.stringify(message);
            res.write(`id: ${message.id || this.generateMessageId()}\n`);
            res.write(`event: ${message.type || 'message'}\n`);
            res.write(`data: ${data}\n\n`);
        } catch (err) {
            console.error('Error sending SSE message:', err);
        }
    }
    
    // 广播消息给所有客户端
    broadcast(message) {
        const deadClients = [];
        
        for (const [clientId, client] of this.clients) {
            try {
                this.sendSSEMessage(client.response, message);
            } catch (err) {
                console.error(`Error sending to client ${clientId}:`, err);
                deadClients.push(clientId);
            }
        }
        
        // 清理断开的客户端
        deadClients.forEach(clientId => {
            this.clients.delete(clientId);
        });
        
        console.log(`Broadcasted message to ${this.clients.size} clients`);
    }
    
    // 发送队列中的消息
    sendQueuedMessages(res) {
        this.messageQueue.forEach(message => {
            this.sendSSEMessage(res, message);
        });
    }
    
    // 启动心跳检测
    startHeartbeat() {
        setInterval(() => {
            const heartbeatMessage = {
                type: 'heartbeat',
                data: { timestamp: Date.now() },
                id: this.generateMessageId()
            };
            
            this.broadcast(heartbeatMessage);
            
            // 清理超时的客户端
            this.cleanupTimeoutClients();
            
        }, this.heartbeatInterval);
    }
    
    // 清理超时的客户端
    cleanupTimeoutClients() {
        const now = Date.now();
        const timeout = 60000; // 60秒超时
        const deadClients = [];
        
        for (const [clientId, client] of this.clients) {
            if (now - client.lastPing > timeout) {
                deadClients.push(clientId);
            }
        }
        
        deadClients.forEach(clientId => {
            console.log(`Cleaning up timeout client: ${clientId}`);
            this.clients.delete(clientId);
        });
    }
    
    // 清理客户端
    cleanupClient(socket) {
        for (const [clientId, client] of this.clients) {
            if (client.response.socket === socket) {
                this.clients.delete(clientId);
                console.log(`Cleaned up client: ${clientId}`);
                break;
            }
        }
    }
    
    // 生成客户端ID
    generateClientId() {
        return crypto.randomBytes(16).toString('hex');
    }
    
    // 生成消息ID
    generateMessageId() {
        return Date.now().toString(36) + Math.random().toString(36).substr(2);
    }
}

// 创建并启动服务器
const sseServer = new SSEServer();
const server = sseServer.createServer();

const PORT = process.env.PORT || 3000;
const HOST = process.env.HOST || '0.0.0.0';

server.listen(PORT, HOST, () => {
    console.log(`SSE Server running on http://${HOST}:${PORT}`);
    console.log(`Health check: http://${HOST}:${PORT}/health`);
    console.log(`SSE endpoint: http://${HOST}:${PORT}/api/sse`);
    console.log(`Broadcast endpoint: http://${HOST}:${PORT}/api/broadcast (POST)`);
});

// 优雅关闭
process.on('SIGTERM', () => {
    console.log('SIGTERM received, shutting down gracefully');
    server.close(() => {
        console.log('Server closed');
        process.exit(0);
    });
});

process.on('SIGINT', () => {
    console.log('SIGINT received, shutting down gracefully');
    server.close(() => {
        console.log('Server closed');
        process.exit(0);
    });
});

module.exports = SSEServer;