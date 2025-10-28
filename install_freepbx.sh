#!/bin/bash
#
# ПОЛНАЯ УСТАНОВКА FREEPBX
# Исправленная версия
#

set -euo pipefail

# Проверка прав
if [[ $EUID -ne 0 ]]; then
   echo "❌ Ошибка: этот скрипт должен быть запущен от root"
   exit 1
fi

echo "🚀 Начинаем установку FreePBX..."

# Проверяем Asterisk
if ! systemctl is-active --quiet asterisk; then
    echo "❌ Asterisk не запущен, пытаемся запустить..."
    systemctl start asterisk
    sleep 5
    
    if ! systemctl is-active --quiet asterisk; then
        echo "❌ Не удалось запустить Asterisk"
        echo "Установите Asterisk сначала:"
        echo "curl -Ls https://raw.githubusercontent.com/trifonovmark43-arch/asterisk-auto-install/main/install_asterisk.sh | sed 's/\r$//' | bash"
        exit 1
    fi
fi

echo "✅ Asterisk запущен"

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
a2dissite 000-default.conf 2>/dev/null || true

# Создаем виртуальный хост
cat > /etc/apache2/sites-available/freepbx.conf << 'EOF'
<VirtualHost *:80>
    ServerName localhost
    DocumentRoot /var/www/html
    <Directory /var/www/html>
        Options Indexes FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
EOF

a2ensite freepbx.conf
systemctl restart apache2

# Настраиваем PHP
echo "⚙️ Настройка PHP..."
for php_ini in /etc/php/*/apache2/php.ini; do
    sed -i 's/^memory_limit = .*/memory_limit = 256M/' "$php_ini"
    sed -i 's/^upload_max_filesize = .*/upload_max_filesize = 20M/' "$php_ini"
    sed -i 's/^post_max_size = .*/post_max_size = 20M/' "$php_ini"
    sed -i 's/^max_execution_time = .*/max_execution_time = 300/' "$php_ini"
done

systemctl restart apache2

# Создаем пользователя если нет
if ! id "asterisk" &>/dev/null; then
    adduser --quiet --system --group --home /var/lib/asterisk asterisk
fi

usermod -a -G asterisk www-data

# Скачиваем FreePBX если не скачан
echo "📥 Скачивание FreePBX..."
cd /usr/src
if [ ! -f "freepbx-16.0-latest.tgz" ]; then
    wget -q https://mirror.freepbx.org/modules/packages/freepbx/freepbx-16.0-latest.tgz
fi

# Распаковываем если не распакован
if [ ! -d "/usr/src/freepbx" ]; then
    echo "📦 Распаковка FreePBX..."
    tar xfz freepbx-16.0-latest.tgz
fi

cd freepbx

# Останавливаем Asterisk для установки
echo "⏹️ Остановка Asterisk..."
systemctl stop asterisk

# Устанавливаем FreePBX с правильными параметрами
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
  --force

# Настраиваем права
echo "🔐 Настройка прав доступа..."
chown -R asterisk:asterisk /var/www/html
chown -R asterisk:asterisk /var/lib/asterisk
chown -R asterisk:asterisk /var/spool/asterisk
chown -R asterisk:asterisk /var/log/asterisk
chmod -R 755 /var/www/html

# Запускаем службы
echo "🚀 Запуск служб..."
systemctl restart apache2
systemctl restart mariadb
/usr/sbin/fwconsole start

# Создаем скрипт миграции пользователей
cat > /root/migrate_to_freepbx.sh << 'EOF'
#!/bin/bash
echo "🔄 Миграция пользователей в FreePBX..."

# Останавливаем старый Asterisk
systemctl stop asterisk

# Резервируем старые конфиги
cp /etc/asterisk/pjsip.conf /etc/asterisk/pjsip.conf.backup
cp /etc/asterisk/extensions.conf /etc/asterisk/extensions.conf.backup

# Импортируем пользователей в базу FreePBX
mysql asterisk << 'SQL'
-- Очищаем старые данные (осторожно!)
DELETE FROM ps_aors;
DELETE FROM ps_auths;
DELETE FROM ps_endpoints;

-- Добавляем пользователей
INSERT INTO ps_aors (id, max_contacts, qualify_frequency) VALUES 
('110', 1, 30), ('120', 1, 30), ('130', 1, 30),
('140', 1, 30), ('150', 1, 30), ('160', 1, 30);

INSERT INTO ps_auths (id, auth_type, password, username) VALUES 
('110', 'userpass', '110pass', '110'),
('120', 'userpass', '120pass', '120'), 
('130', 'userpass', '130pass', '130'),
('140', 'userpass', '140pass', '140'),
('150', 'userpass', '150pass', '150'),
('160', 'userpass', '160pass', '160');

INSERT INTO ps_endpoints (id, transport, context, disallow, allow, auth, aors, direct_media, force_rport, rewrite_contact, rtp_symmetric) VALUES 
('110', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '110', '110', 'no', 'yes', 'yes', 'yes'),
('120', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '120', '120', 'no', 'yes', 'yes', 'yes'),
('130', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '130', '130', 'no', 'yes', 'yes', 'yes'),
('140', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '140', '140', 'no', 'yes', 'yes', 'yes'),
('150', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '150', '150', 'no', 'yes', 'yes', 'yes'),
('160', 'transport-udp', 'from-internal', 'all', 'ulaw,alaw,gsm', '160', '160', 'no', 'yes', 'yes', 'yes');
SQL

# Перезагружаем конфигурацию FreePBX
/usr/sbin/fwconsole reload

echo "✅ Миграция завершена!"
echo "Пользователи 110-160 перенесены в FreePBX"
echo "Веб-интерфейс: http://$(hostname -I | awk '{print $1}')"
EOF

chmod +x /root/migrate_to_freepbx.sh

# Финальная проверка
echo "✅ Проверка установки..."
sleep 5

if systemctl is-active --quiet apache2 && systemctl is-active --quiet mariadb; then
    echo "✅ Apache и MariaDB запущены"
else
    echo "❌ Ошибка: службы не запущены"
fi

if /usr/sbin/fwconsole status | grep -q "Running"; then
    echo "✅ FreePBX запущен"
else
    echo "❌ Ошибка: FreePBX не запущен"
    echo "Попробуйте запустить вручную: /usr/sbin/fwconsole start"
fi

# Итоговая информация
echo
echo "🎉 Установка FreePBX завершена!"
echo
echo "🌐 Веб-интерфейс:"
echo "   URL: http://$(hostname -I | awk '{print $1}')"
echo "   или: http://localhost"
echo
echo "🔑 Данные для входа:"
echo "   Логин: admin"
echo "   Пароль: admin"
echo
echo "⚠️  ВАЖНО: При первом входе смените пароль!"
echo
echo "📋 Следующие шаги:"
echo "   1. Откройте веб-браузер и перейдите по URL выше"
echo "   2. Войдите с логином admin / пароль admin"
echo "   3. Смените пароль администратора"
echo "   4. Запустите миграцию пользователей: /root/migrate_to_freepbx.sh"
echo
echo "🔧 Полезные команды:"
echo "   /usr/sbin/fwconsole start    - запустить FreePBX"
echo "   /usr/sbin/fwconsole stop     - остановить FreePBX"
echo "   /usr/sbin/fwconsole restart  - перезапустить FreePBX"
echo "   /usr/sbin/fwconsole reload   - перезагрузить конфигурацию"
echo "   /usr/sbin/fwconsole status   - статус FreePBX"
echo
echo "------------------------------------------"
