cat > /root/migrate_extensions_to_freepbx.sh << 'EOF'
#!/bin/bash
#
# МИГРАЦИЯ РАСШИРЕНИЙ В FREEPBX
#

echo "Миграция расширений в FreePBX..."

# Создаем SQL для добавления расширений
SQL_FILE="/tmp/migrate_extensions.sql"

cat > $SQL_FILE << 'SQLEND'
-- Добавляем расширения для внутренних номеров
INSERT IGNORE INTO asterisk.asteriskrest_phones (id, tech, dial, devicetype, user, description, emergency_cid) 
VALUES 
(110, 'pjsip', 'PJSIP/110', 'fixed', 'user_110', 'User 110', ''),
(120, 'pjsip', 'PJSIP/120', 'fixed', 'user_120', 'User 120', ''),
(130, 'pjsip', 'PJSIP/130', 'fixed', 'user_130', 'User 130', ''),
(140, 'pjsip', 'PJSIP/140', 'fixed', 'user_140', 'User 140', ''),
(150, 'pjsip', 'PJSIP/150', 'fixed', 'user_150', 'User 150', ''),
(160, 'pjsip', 'PJSIP/160', 'fixed', 'user_160', 'User 160', '');

-- Добавляем расширения в диалплан FreePBX
INSERT IGNORE INTO asterisk.extensions (context, exten, priority, app, appdata) 
VALUES 
('from-internal', '110', 1, 'Dial', 'PJSIP/110,30'),
('from-internal', '120', 1, 'Dial', 'PJSIP/120,30'),
('from-internal', '130', 1, 'Dial', 'PJSIP/130,30'),
('from-internal', '140', 1, 'Dial', 'PJSIP/140,30'),
('from-internal', '150', 1, 'Dial', 'PJSIP/150,30'),
('from-internal', '160', 1, 'Dial', 'PJSIP/160,30'),
('from-internal', '998', 1, 'Answer', ''),
('from-internal', '998', 2, 'Echo', ''),
('from-internal', '888', 1, 'Answer', ''),
('from-internal', '888', 2, 'MeetMe', '888,M');
SQLEND

# Импортируем данные
mysql asterisk < $SQL_FILE

# Перезагружаем конфигурацию
/usr/sbin/fwconsole reload

echo "Миграция расширений завершена!"
echo "Расширения 110-160, 888, 998 перенесены в FreePBX"
EOF

chmod +x /root/migrate_extensions_to_freepbx.sh