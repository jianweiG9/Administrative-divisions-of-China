# Nginx SSE 长连接最佳配置方案

这是一套完整的、安全可靠、简单好用的 Nginx 配置 SSE（Server-Sent Events）长连接解决方案。

## 🚀 方案特点

- **安全可靠**: 包含 CORS、DDoS 防护、连接限制等安全措施
- **高性能**: 优化的缓冲、超时和连接保持设置
- **简单易用**: 开箱即用的配置文件和示例代码
- **生产就绪**: 包含监控、日志、错误处理等生产环境必需功能

## 📁 文件结构

```
/workspace/
├── nginx-sse.conf          # 主要的 Nginx SSE 配置文件
├── nginx-security.conf     # 安全配置补充文件
├── backend-example.js      # Node.js SSE 后端示例
├── client-example.html     # 前端测试页面
└── README.md              # 使用说明（本文件）
```

## 🔧 快速部署

### 1. 安装 Nginx

```bash
# Ubuntu/Debian
sudo apt update && sudo apt install nginx

# CentOS/RHEL
sudo yum install nginx
# 或 (较新版本)
sudo dnf install nginx

# macOS
brew install nginx
```

### 2. 配置 Nginx

```bash
# 备份原配置
sudo cp /etc/nginx/nginx.conf /etc/nginx/nginx.conf.backup

# 使用我们的配置
sudo cp nginx-sse.conf /etc/nginx/sites-available/sse-site
sudo ln -s /etc/nginx/sites-available/sse-site /etc/nginx/sites-enabled/

# 可选：使用安全配置补充
sudo cp nginx-security.conf /etc/nginx/conf.d/
```

### 3. 修改配置文件

编辑 `/etc/nginx/sites-available/sse-site`：

```nginx
# 修改以下内容为你的实际值
server_name your-domain.com;                    # 改为你的域名
ssl_certificate /path/to/your/cert.pem;         # SSL 证书路径
ssl_certificate_key /path/to/your/key.pem;      # SSL 私钥路径

# 后端服务器地址
upstream backend_servers {
    server 127.0.0.1:3000;  # 改为你的后端服务地址
}
```

### 4. 启动后端服务

```bash
# 安装 Node.js 依赖（如果需要）
npm init -y

# 启动示例后端
node backend-example.js
```

### 5. 启动 Nginx

```bash
# 测试配置
sudo nginx -t

# 启动/重启 Nginx
sudo systemctl restart nginx
sudo systemctl enable nginx
```

### 6. 测试连接

在浏览器中打开 `client-example.html` 或访问你配置的域名，测试 SSE 连接。

## 📊 配置说明

### 核心 SSE 配置

```nginx
location /api/sse {
    # 关键设置：禁用缓冲
    proxy_buffering off;
    proxy_cache off;
    
    # SSE 必需头部
    add_header Content-Type 'text/event-stream';
    add_header Cache-Control 'no-cache, no-store, must-revalidate';
    add_header Connection 'keep-alive';
    
    # 超时设置
    proxy_read_timeout 300s;
    keepalive_timeout 300s;
}
```

### 安全特性

1. **连接限制**: 防止单个 IP 过多连接
2. **CORS 配置**: 安全的跨域设置
3. **DDoS 防护**: 请求频率限制
4. **SSL/TLS**: 强制 HTTPS 加密
5. **安全头部**: 防 XSS、点击劫持等

### 性能优化

1. **连接保持**: 长连接复用
2. **负载均衡**: 支持多后端服务器
3. **缓存策略**: 静态资源缓存，SSE 禁用缓存
4. **压缩设置**: 合理的 gzip 配置

## 🔍 监控和调试

### 日志位置

```bash
# 错误日志
tail -f /var/log/nginx/sse_error.log

# 访问日志
tail -f /var/log/nginx/sse_access.log
```

### 健康检查

```bash
# 检查后端健康状态
curl http://localhost:3000/health

# 检查 Nginx 状态
curl -I http://your-domain.com/health
```

### 连接测试

```bash
# 测试 SSE 连接
curl -H "Accept: text/event-stream" http://your-domain.com/api/sse

# 发送广播消息
curl -X POST http://your-domain.com/api/broadcast \
  -H "Content-Type: application/json" \
  -d '{"type":"test","data":{"message":"Hello SSE!"}}'
```

## ⚙️ 高级配置

### 自定义连接限制

```nginx
# 调整连接数限制
limit_conn_zone $binary_remote_addr zone=sse_conn_limit:10m;
limit_conn sse_conn_limit 10;  # 每IP最多10个连接
```

### 认证集成

```nginx
# JWT 认证示例
location /api/sse {
    auth_request /auth;  # 认证端点
    # ... 其他配置
}

location = /auth {
    internal;
    proxy_pass http://auth-service/validate;
}
```

### 地理位置限制

```nginx
# 限制特定国家/地区
geo $allowed_country {
    default 0;
    CN 1;  # 允许中国
    US 1;  # 允许美国
}

server {
    if ($allowed_country = 0) {
        return 403;
    }
}
```

## 🐛 常见问题

### 1. 连接立即断开

**原因**: 通常是缓冲设置问题
**解决**: 确保设置了 `proxy_buffering off`

### 2. 消息延迟

**原因**: 启用了 gzip 或缓存
**解决**: 对 SSE 端点禁用 gzip 和缓存

### 3. CORS 错误

**原因**: 跨域配置不正确
**解决**: 检查 `Access-Control-Allow-Origin` 设置

### 4. 连接数限制

**原因**: `limit_conn` 设置过低
**解决**: 根据需求调整连接限制

### 5. SSL 证书问题

**原因**: 证书路径错误或过期
**解决**: 检查证书文件和权限

## 📈 性能调优

### 系统级优化

```bash
# 增加文件描述符限制
echo "* soft nofile 65535" >> /etc/security/limits.conf
echo "* hard nofile 65535" >> /etc/security/limits.conf

# 优化内核参数
echo "net.core.somaxconn = 65535" >> /etc/sysctl.conf
echo "net.ipv4.tcp_max_syn_backlog = 65535" >> /etc/sysctl.conf
sysctl -p
```

### Nginx 工作进程优化

```nginx
# nginx.conf
worker_processes auto;
worker_connections 4096;
worker_rlimit_nofile 65535;
```

## 🔐 安全最佳实践

1. **使用 HTTPS**: 生产环境必须启用 SSL
2. **限制连接**: 设置合理的连接数限制
3. **认证授权**: 实现适当的身份验证
4. **监控日志**: 定期检查访问和错误日志
5. **更新维护**: 保持 Nginx 和系统更新

## 📞 技术支持

如果遇到问题，请检查：

1. Nginx 错误日志: `/var/log/nginx/error.log`
2. 后端服务日志
3. 浏览器开发者工具网络面板
4. 防火墙和端口设置

## 📄 许可证

本配置方案采用 MIT 许可证，可自由使用和修改。

---

**注意**: 在生产环境使用前，请根据实际需求调整配置参数，特别是域名、SSL 证书路径和后端服务器地址。