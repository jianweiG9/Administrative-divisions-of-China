#!/bin/bash

# Nginx SSE 配置部署脚本
# 使用方法: ./deploy.sh [domain] [backend_port]

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 默认值
DEFAULT_DOMAIN="localhost"
DEFAULT_PORT="3000"
DOMAIN=${1:-$DEFAULT_DOMAIN}
BACKEND_PORT=${2:-$DEFAULT_PORT}

echo -e "${BLUE}=== Nginx SSE 配置部署脚本 ===${NC}"
echo -e "${YELLOW}域名: $DOMAIN${NC}"
echo -e "${YELLOW}后端端口: $BACKEND_PORT${NC}"
echo

# 检查是否为 root 用户
check_root() {
    if [[ $EUID -eq 0 ]]; then
        echo -e "${YELLOW}警告: 正在以 root 用户运行${NC}"
        read -p "继续? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi
}

# 检查系统类型
detect_os() {
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        OS=$ID
        VER=$VERSION_ID
    else
        echo -e "${RED}无法检测操作系统类型${NC}"
        exit 1
    fi
    
    echo -e "${GREEN}检测到系统: $OS $VER${NC}"
}

# 安装 Nginx
install_nginx() {
    echo -e "${BLUE}正在安装 Nginx...${NC}"
    
    case $OS in
        ubuntu|debian)
            sudo apt update
            sudo apt install -y nginx
            ;;
        centos|rhel|fedora)
            if command -v dnf &> /dev/null; then
                sudo dnf install -y nginx
            else
                sudo yum install -y nginx
            fi
            ;;
        *)
            echo -e "${RED}不支持的操作系统: $OS${NC}"
            exit 1
            ;;
    esac
    
    echo -e "${GREEN}Nginx 安装完成${NC}"
}

# 检查 Nginx 是否已安装
check_nginx() {
    if ! command -v nginx &> /dev/null; then
        echo -e "${YELLOW}Nginx 未安装，正在安装...${NC}"
        install_nginx
    else
        echo -e "${GREEN}Nginx 已安装${NC}"
    fi
}

# 备份现有配置
backup_config() {
    echo -e "${BLUE}备份现有配置...${NC}"
    
    if [[ -f /etc/nginx/nginx.conf ]]; then
        sudo cp /etc/nginx/nginx.conf /etc/nginx/nginx.conf.backup.$(date +%Y%m%d_%H%M%S)
        echo -e "${GREEN}已备份 nginx.conf${NC}"
    fi
    
    if [[ -d /etc/nginx/sites-available ]]; then
        SITE_CONFIG="/etc/nginx/sites-available/sse-site"
        if [[ -f $SITE_CONFIG ]]; then
            sudo cp $SITE_CONFIG $SITE_CONFIG.backup.$(date +%Y%m%d_%H%M%S)
            echo -e "${GREEN}已备份站点配置${NC}"
        fi
    fi
}

# 创建配置文件
create_config() {
    echo -e "${BLUE}创建 Nginx 配置...${NC}"
    
    # 创建站点配置目录
    sudo mkdir -p /etc/nginx/sites-available
    sudo mkdir -p /etc/nginx/sites-enabled
    
    # 复制并修改配置文件
    sudo cp nginx-sse.conf /etc/nginx/sites-available/sse-site
    
    # 替换域名和端口
    sudo sed -i "s/your-domain.com/$DOMAIN/g" /etc/nginx/sites-available/sse-site
    sudo sed -i "s/127.0.0.1:3000/127.0.0.1:$BACKEND_PORT/g" /etc/nginx/sites-available/sse-site
    
    # 如果是 localhost，禁用 SSL 重定向
    if [[ "$DOMAIN" == "localhost" || "$DOMAIN" == "127.0.0.1" ]]; then
        sudo sed -i '/return 301 https/s/^/#/' /etc/nginx/sites-available/sse-site
        sudo sed -i '/listen 443 ssl/s/^/#/' /etc/nginx/sites-available/sse-site
        sudo sed -i '/ssl_/s/^/#/' /etc/nginx/sites-available/sse-site
    fi
    
    # 启用站点
    sudo ln -sf /etc/nginx/sites-available/sse-site /etc/nginx/sites-enabled/
    
    # 复制安全配置
    if [[ -f nginx-security.conf ]]; then
        sudo cp nginx-security.conf /etc/nginx/conf.d/
        echo -e "${GREEN}已安装安全配置${NC}"
    fi
    
    echo -e "${GREEN}配置文件创建完成${NC}"
}

# 创建日志目录
create_logs() {
    echo -e "${BLUE}创建日志目录...${NC}"
    
    sudo mkdir -p /var/log/nginx
    sudo chown -R www-data:www-data /var/log/nginx 2>/dev/null || \
    sudo chown -R nginx:nginx /var/log/nginx 2>/dev/null || \
    echo -e "${YELLOW}警告: 无法设置日志目录权限${NC}"
    
    echo -e "${GREEN}日志目录创建完成${NC}"
}

# 测试配置
test_config() {
    echo -e "${BLUE}测试 Nginx 配置...${NC}"
    
    if sudo nginx -t; then
        echo -e "${GREEN}配置测试通过${NC}"
    else
        echo -e "${RED}配置测试失败${NC}"
        exit 1
    fi
}

# 启动服务
start_services() {
    echo -e "${BLUE}启动服务...${NC}"
    
    # 启动 Nginx
    sudo systemctl enable nginx
    sudo systemctl restart nginx
    
    if sudo systemctl is-active --quiet nginx; then
        echo -e "${GREEN}Nginx 启动成功${NC}"
    else
        echo -e "${RED}Nginx 启动失败${NC}"
        sudo systemctl status nginx
        exit 1
    fi
}

# 安装 Node.js 依赖
install_node_deps() {
    echo -e "${BLUE}检查 Node.js...${NC}"
    
    if ! command -v node &> /dev/null; then
        echo -e "${YELLOW}Node.js 未安装，请手动安装 Node.js${NC}"
        echo "Ubuntu/Debian: curl -fsSL https://deb.nodesource.com/setup_lts.x | sudo -E bash - && sudo apt-get install -y nodejs"
        echo "CentOS/RHEL: curl -fsSL https://rpm.nodesource.com/setup_lts.x | sudo bash - && sudo yum install -y nodejs"
        return
    fi
    
    echo -e "${GREEN}Node.js 已安装: $(node --version)${NC}"
    
    if [[ -f package.json ]]; then
        echo -e "${BLUE}安装 Node.js 依赖...${NC}"
        npm install
        echo -e "${GREEN}依赖安装完成${NC}"
    fi
}

# 创建系统服务
create_systemd_service() {
    echo -e "${BLUE}创建系统服务...${NC}"
    
    cat > /tmp/sse-backend.service << EOF
[Unit]
Description=SSE Backend Server
After=network.target

[Service]
Type=simple
User=www-data
WorkingDirectory=$(pwd)
ExecStart=/usr/bin/node backend-example.js
Restart=always
RestartSec=10
Environment=NODE_ENV=production
Environment=PORT=$BACKEND_PORT

[Install]
WantedBy=multi-user.target
EOF
    
    sudo mv /tmp/sse-backend.service /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable sse-backend
    
    echo -e "${GREEN}系统服务创建完成${NC}"
}

# 启动后端服务
start_backend() {
    if command -v node &> /dev/null && [[ -f backend-example.js ]]; then
        echo -e "${BLUE}启动后端服务...${NC}"
        
        # 检查端口是否被占用
        if lsof -Pi :$BACKEND_PORT -sTCP:LISTEN -t >/dev/null 2>&1; then
            echo -e "${YELLOW}端口 $BACKEND_PORT 已被占用${NC}"
            read -p "是否停止现有服务? (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                sudo pkill -f "node.*backend-example.js" || true
                sleep 2
            fi
        fi
        
        # 创建并启动系统服务
        create_systemd_service
        sudo systemctl start sse-backend
        
        if sudo systemctl is-active --quiet sse-backend; then
            echo -e "${GREEN}后端服务启动成功${NC}"
        else
            echo -e "${RED}后端服务启动失败${NC}"
            sudo systemctl status sse-backend
        fi
    else
        echo -e "${YELLOW}跳过后端服务启动（Node.js 未安装或文件不存在）${NC}"
    fi
}

# 显示部署结果
show_results() {
    echo
    echo -e "${GREEN}=== 部署完成 ===${NC}"
    echo -e "${BLUE}配置信息:${NC}"
    echo "  域名: $DOMAIN"
    echo "  后端端口: $BACKEND_PORT"
    echo "  Nginx 配置: /etc/nginx/sites-available/sse-site"
    echo "  日志目录: /var/log/nginx/"
    echo
    echo -e "${BLUE}测试命令:${NC}"
    echo "  健康检查: curl http://$DOMAIN/health"
    echo "  SSE 连接: curl -H 'Accept: text/event-stream' http://$DOMAIN/api/sse"
    echo "  发送消息: curl -X POST http://$DOMAIN/api/broadcast -H 'Content-Type: application/json' -d '{\"type\":\"test\",\"data\":{\"message\":\"Hello!\"}}'"
    echo
    echo -e "${BLUE}服务管理:${NC}"
    echo "  重启 Nginx: sudo systemctl restart nginx"
    echo "  查看 Nginx 状态: sudo systemctl status nginx"
    echo "  重启后端: sudo systemctl restart sse-backend"
    echo "  查看后端状态: sudo systemctl status sse-backend"
    echo
    echo -e "${BLUE}日志查看:${NC}"
    echo "  Nginx 错误日志: sudo tail -f /var/log/nginx/sse_error.log"
    echo "  Nginx 访问日志: sudo tail -f /var/log/nginx/sse_access.log"
    echo "  后端日志: sudo journalctl -u sse-backend -f"
    echo
}

# 主函数
main() {
    echo -e "${BLUE}开始部署...${NC}"
    
    check_root
    detect_os
    check_nginx
    backup_config
    create_config
    create_logs
    test_config
    start_services
    install_node_deps
    start_backend
    show_results
    
    echo -e "${GREEN}部署完成！${NC}"
}

# 执行主函数
main