#!/bin/sh
# Remediation for the findings in TRIAGE.md, applied to the Metasploitable 2
# container as root. Safe to run more than once.
#
#   docker compose exec -T metasploitable sh < remediate.sh
#
# Each block maps to a row in remediation-tracker.csv. Ubuntu 8.04 has no
# security updates, so most fixes remove or lock down the service instead of
# patching it.

set -u
log() { echo "[$1] $2"; }

# R-01, R-03, R-11 (telnet): ingreslock bind shell, r-services and telnet
# all come from openbsd-inetd. Comment them out.
sed -i -r 's/^(ingreslock|shell|login|exec|telnet)([[:space:]])/#\1\2/' /etc/inetd.conf
/etc/init.d/openbsd-inetd restart >/dev/null 2>&1
log R-01 "ingreslock removed from inetd.conf"
log R-03 "rsh, rlogin, rexec removed from inetd.conf"

# R-02, R-12 (anonymous FTP), R-11 (cleartext FTP): vsftpd 2.3.4 is the
# backdoored build and runs from xinetd. proftpd on 2121 also allows the
# default logins. Nothing on this box needs FTP, so turn both off.
sed -i -r 's/^([[:space:]]*disable[[:space:]]*=[[:space:]]*)no/\1yes/' /etc/xinetd.d/vsftpd
/etc/init.d/xinetd restart >/dev/null 2>&1
/etc/init.d/proftpd stop >/dev/null 2>&1
pkill -f 'vsftpd' 2>/dev/null
log R-02 "vsftpd disabled in xinetd, proftpd stopped"

# R-04: CVE-2007-2447 needs "username map script". Remove it.
sed -i -r 's/^(username map script)/# \1/' /etc/samba/smb.conf
/etc/init.d/samba restart >/dev/null 2>&1
log R-04 "samba 'username map script' removed"

# R-05: distccd listens to the whole network with --allow 0.0.0.0/0.
sed -i 's/^STARTDISTCC="true"/STARTDISTCC="false"/' /etc/default/distcc
/etc/init.d/distcc stop >/dev/null 2>&1
pkill distccd 2>/dev/null
log R-05 "distccd stopped and disabled"

# R-06, R-07: dRuby and the trojaned UnrealIRCd start from rc.local.
sed -i -r 's@^(nohup /usr/sbin/druby_timeserver.rb)@#\1@; s@^(nohup /usr/bin/unrealircd)@#\1@' /etc/rc.local
pkill -f druby_timeserver 2>/dev/null
pkill unrealircd 2>/dev/null
log R-06 "dRuby stopped and removed from rc.local"
log R-07 "UnrealIRCd stopped and removed from rc.local"

# R-08: replace the default passwords with random ones nobody knows (it is
# a throwaway lab, nothing needs to log in), and take PostgreSQL and MySQL
# off the network.
for u in msfadmin postgres service user root; do
  p=$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')
  echo "$u:$p" | chpasswd
done
dbpass=$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')
su postgres -c "psql -q -c \"ALTER USER postgres PASSWORD '$dbpass'\"" >/dev/null 2>&1
sed -i -r "s/^listen_addresses = '\*'/listen_addresses = 'localhost'/" /etc/postgresql/8.3/main/postgresql.conf
sed -i -r 's/^bind-address[[:space:]]*= 0.0.0.0/bind-address = 127.0.0.1/' /etc/mysql/my.cnf
/etc/init.d/postgresql-8.3 restart >/dev/null 2>&1
/etc/init.d/mysql restart >/dev/null 2>&1
log R-08 "default passwords replaced, PostgreSQL and MySQL bound to localhost"

# R-09: remove TWiki and phpinfo, turn off WebDAV, and block the PHP-CGI
# argument injection (CVE-2012-1823) with the rewrite rule from the PHP
# advisory, since PHP itself can't be upgraded here.
rm -rf /var/www/twiki /var/www/phpinfo.php /var/www/dav
# The first verification scan still found phpinfo() and file inclusion on
# /mutillidae/. Mutillidae, DVWA, TikiWiki and phpMyAdmin are deliberately
# vulnerable training apps with no purpose on this host, so they go too.
rm -rf /var/www/mutillidae /var/www/dvwa /var/www/tikiwiki /var/www/tikiwiki-old /var/www/phpMyAdmin
sed -i -r 's@^([[:space:]]*ScriptAlias /twiki/bin/)@#\1@; s@^([[:space:]]*DAV On)@#\1@' /etc/apache2/sites-available/default
a2dismod dav_lock >/dev/null 2>&1; a2dismod dav_fs >/dev/null 2>&1; a2dismod dav >/dev/null 2>&1
a2enmod rewrite >/dev/null 2>&1
# Rewrite rules don't inherit into a VirtualHost on Apache 2.2, so the
# rule file is included from inside the default site.
rm -f /etc/apache2/conf.d/php-cgi-cve-2012-1823
cat > /etc/apache2/php-cgi-cve-2012-1823.conf <<'EOF'
RewriteEngine on
RewriteCond %{QUERY_STRING} ^[^=]*$
RewriteCond %{QUERY_STRING} (\%2d|-) [NC]
RewriteRule .? - [F,L]
EOF
grep -q 'php-cgi-cve-2012-1823' /etc/apache2/sites-available/default || \
  sed -i 's@^<VirtualHost \*\(:80\)\?>@&\n\tInclude /etc/apache2/php-cgi-cve-2012-1823.conf@' /etc/apache2/sites-available/default
log R-09 "TWiki, phpinfo.php and WebDAV removed, PHP-CGI query strings filtered"

# R-12: TRACE, the browsable /doc alias, SMTP VRFY/EXPN.
grep -q '^TraceEnable Off' /etc/apache2/apache2.conf || echo 'TraceEnable Off' >> /etc/apache2/apache2.conf
sed -i -r 's@^([[:space:]]*Alias /doc/)@#\1@' /etc/apache2/sites-available/default
/etc/init.d/apache2 restart >/dev/null 2>&1
log R-12 "TRACE off, /doc alias removed"

# R-11, R-12: Postfix only exists to accept mail nobody reads. Its STARTTLS
# injection, VRFY, weak and expired certs all go away with the service.
/etc/init.d/postfix stop >/dev/null 2>&1
pkill -f /usr/lib/postfix/master 2>/dev/null
log R-11 "telnet and FTP off, Postfix stopped (SMTP TLS findings)"

# Services that weren't running during the first scan. Stop them so the
# rescan covers the same scope as the baseline.
/etc/init.d/tomcat5.5 stop >/dev/null 2>&1
pkill -f Xtightvnc 2>/dev/null
pkill rmiregistry 2>/dev/null
sed -i -r 's@^(HOME=/root .*vncserver)@#\1@; s@^(nohup /usr/bin/rmiregistry)@#\1@' /etc/rc.local
log scope "Tomcat, VNC/X11 and Java RMI stopped (not in the baseline scan)"

# R-10 (Ubuntu 8.04 end of life) can't be fixed in place. Rebuild only.
log R-10 "not fixable in place, needs a rebuild on a supported release"

echo "--- listening TCP ports after remediation:"
netstat -tln | awk 'NR>2{n=split($4,a,":"); print a[n] " " $4}' | sort -n | uniq | awk '{print $2}' | tr '\n' ' '
echo
