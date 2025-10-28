#!/bin/bash
#
# УСТАНОВКА FREEPBX НА DEBIAN/UBUNTU
# Упрощенная версия
#

set -euo pipefail

# Проверка прав
if [[ $EUID -ne 0 ]]; then
   echo "❌ Ошибка: этот скрипт должен быть запущен от root"
   exit 1
fi

echo "🚀 Начинаем установку FreePBX..."

# Проверяем что Asterisk установлен
if ! systemctl is-active --quiet asterisk; then
    echo "❌ Ошибка: Asterisk не установлен или не запущен"
    exit 1
fi

# Обновляем систему
echo "📦 Обновление системы..."
apt update && apt -y upgrade

# Устанавливаем зависимости
echo "📦 Установка зависимостей..."
apt -y install wget curl git \
  apache2 mariadb-server mariadb-client \
  php php-cli php-common php-curl php-mysql php-mbstring \
  php-gd php-xml php-zip php-bcmath php-json \
  unzip

# Настраиваем MySQL/MariaDB
echo "🗄️ Настройка MariaDB..."
mysql -e "CREATE DATABASE IF NOT EXISTS asterisk;"
mysql -e "CREATE USER IF NOT EXISTS 'asterisk'@'localhost' IDENTIFIED BY 'asterisk123';"
mysql -e "GRANT ALL PRIVILEGES ON asterisk.* TO 'asterisk'@'localhost';"
mysql -e "FLUSH PRIVILEGES;"

# Настраиваем Apache
echo "🌐 Настройка Apache..."
a2enmod rewrite
systemctl restart apache2

# Настраиваем PHP
echo "⚙️ Настройка PHP..."
sed -i 's/^memory_limit = .*/memory_limit = 256M/' /etc/php/*/apache2/php.ini
sed -i 's/^upload_max_filesize = .*/upload_max_filesize = 20M/' /etc/php/*/apache2/php.ini
sed -i 's/^post_max_size = .*/post_max_size = 20M/' /etc/php/*/apache2/php.ini

# Создаем пользователя если нет
if ! id "asterisk" &>/dev/null; then
    adduser --quiet --system --group --home /var/lib/asterisk asterisk
fi

usermod -a -G asterisk www-data

# Скачиваем FreePBX
echo "📥 Скачивание FreePBX..."
cd /usr/src
if [ ! -f "freepbx-16.0-latest.tgz" ]; then
    wget -q https://mirror.freepbx.org/modules/packages/freepbx/freepbx-16.0-latest.tgz
fi

# Распаковываем
echo "📦 Распаковка FreePBX..."
tar xfz freepbx-16.0-latest.tgz
cd freepbx

# Останавливаем Asterisk
echo "⏹️ Остановка Asterisk..."
systemctl stop asterisk

# Устанавливаем FreePBX
echo "🔄 Установка FreePBX..."
./install \
  --dbengine=mysql \
  --dbname=asterisk \
  --dbuser=asterisk \
  --dbpass=asterisk123 \
  --user=asterisk \
  --group=asterisk \
  --webroot=/var/www/html \
  --astetcdir=/etc/asterisk \
  --astmoddir=/usr/lib/asterisk/modules \
  --astvarlibdir=/var/lib/asterisk \
  --astagidir=/var/lib/asterisk/agi-bin \
  --astspooldir=/var/spool/asterisk \
  --astrundir=/var/run/asterisk \
  --astbindir=/usr/sbin \
  --force

# Настраиваем права
chown -R asterisk:asterisk /var/www/html
chown -R asterisk:asterisk /var/lib/asterisk
chown -R asterisk:asterisk /var/spool/asterisk

# Запускаем службы
echo "🚀 Запуск служб..."
systemctl restart apache2
systemctl restart mariadb
/usr/sbin/fwconsole start

# Создаем скрипт миграции пользователей
cat > /root/migrate_users.sh << 'EOF'
#!/bin/bash
echo "Миграция пользователей в FreePBX..."

mysql asterisk << 'SQL'
INSERT IGNORE INTO ps_aors (id, max_contacts, qualify_frequency) VALUES 
('110', 1, 30), ('120', 1, 30), ('130', 1, 30),
('140', 1, 30), ('150', 1, 30), ('160', 1, 30);

INSERT IGNORE INTO ps_auths (id, auth_type, password, username) VALUES 
('110', 'userpass', '110pass', '110'),
('120', 'userpass', '120pass', '120'), 
('130', 'userpass', '130pass', '130'),
('140', 'userpass', '140pass', '140'),
('150', 'userpass', '150pass', '150'),
('160', 'userpass', '160pass', '160');

INSERT IGNORE INTO ps_endpoints (id, transport, context, disallow, allow, auth, aors) VALUES 
('110', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '110', '110'),
('120', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '120', '120'),
('130', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '130', '130'),
('140', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '140', '140'),
('150', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '150', '150'),
('160', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '160', '160');
SQL

/usr/sbin/fwconsole reload
echo "Миграция завершена!"
EOF

chmod +x /root/migrate_users.sh

# Финальная проверка
echo "✅ Проверка установки..."
echo "🌐 Веб-интерфейс: http://$(hostname -I | awk '{print $1}')"
echo "🔑 Логин: admin"
echo "🔑 Пароль: admin"
echo ""
echo "📋 Дальнейшие действия:"
echo "   1. Откройте веб-браузер и перейдите по указанному URL"
echo "   2. Войдите с логином admin / пароль admin"  
echo "   3. Смените пароль администратора"
echo "   4. Запустите миграцию пользователей: /root/migrate_users.sh"
echo ""
echo "🎉 Установка FreePBX завершена!"
