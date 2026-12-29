# Build apache_exporter from a pinned release tag with current Go and dependencies;
# release binaries lag behind Go security fixes.
FROM golang:1.27 AS apache-exporter-build
ARG APACHE_EXPORTER_VERSION=1.1.3
ARG APACHE_EXPORTER_REF=ec3720f9fea0be9b1f85ed40c1c4c5b493c1784f
RUN git init -q /src/apache_exporter && \
    git -C /src/apache_exporter fetch -q --depth 1 https://github.com/Lusitaniae/apache_exporter "$APACHE_EXPORTER_REF" && \
    git -C /src/apache_exporter checkout -q FETCH_HEAD
WORKDIR /src/apache_exporter
RUN go get -u ./... && go mod tidy && \
    CGO_ENABLED=0 go build -trimpath -o /out/apache_exporter \
      -ldflags "-s -w -X github.com/prometheus/common/version.Version=${APACHE_EXPORTER_VERSION} -X github.com/prometheus/common/version.Revision=${APACHE_EXPORTER_REF}" .

FROM almalinux:10
RUN yum -y install wget epel-release && yum -y upgrade && yum clean all

# Maria DB Configuration
COPY build_files/mariadb.repo /etc/yum.repos.d/mariadb.repo
COPY build_files/mariadb.sql /root/mariadb.sql
COPY build_files/server.cnf /etc/my.cnf.d/server.cnf
# Import GPG Keys for MariaDB and EPEL
WORKDIR /etc/pki/rpm-gpg/
RUN wget --progress=dot:giga https://supplychain.mariadb.com/MariaDB-Server-GPG-KEY -O RPM-GPG-KEY-MariaDB && rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-MariaDB

RUN adduser apache -U -u 48 && adduser mysql -U -u 4000

# Precreate all directories
RUN mkdir -p /var/log/siterm-site-fe/LookUpService/ && \
    mkdir -p /var/log/siterm-site-fe/ProvisioningService && \
    mkdir -p /var/log/siterm-site-fe/PolicyService && \
    mkdir -p /var/log/siterm-site-fe/SwitchBackends && \
    mkdir -p /var/log/siterm-site-fe/Debugger && \
    mkdir -p /var/log/siterm-site-fe/DBWorker && \
    mkdir -p /var/log/siterm-site-fe/Config-Fetcher && \
    mkdir -p /var/log/siterm-site-fe/Validator && \
    mkdir -p /var/log/siterm-site-fe/contentdb && \
    mkdir -p /var/log/siterm-site-fe/http-api && \
    mkdir -p /var/log/siterm-site-fe/SNMPMonitoring && \
    mkdir -p /var/log/siterm-site-fe/BGPMonitoring && \
    mkdir -p /var/log/siterm-site-fe/SenseOMonitor && \
    mkdir -p /var/log/siterm-site-fe/SlackReporter && \
    mkdir -p /var/log/siterm-site-fe/DBCleaner && \
    mkdir -p /var/log/mariadb/ && mkdir -p /opt/siterm/config/mysql/ && \
    mkdir -p /var/log/supervisor && mkdir -p /etc/supervisord.d/ && \
    mkdir -p /usr/local/sbin/ && mkdir -p /run/httpd && mkdir -p /etc/cron.d/ && \
    mkdir -p /var/www/wsgi-scripts/ && mkdir -p /etc/cron-scripts/ && mkdir -p /var/www/html/ && \
    mkdir -p "$HOME"/.cargo && touch "$HOME"/.cargo/env

RUN touch /var/log/siterm-site-fe/LookUpService/api.log && \
    touch /var/log/siterm-site-fe/ProvisioningService/api.log && \
    touch /var/log/siterm-site-fe/PolicyService/api.log && \
    touch /var/log/siterm-site-fe/SwitchBackends/api.log && \
    touch /var/log/siterm-site-fe/Debugger/api.log && \
    touch /var/log/siterm-site-fe/DBWorker/api.log && \
    touch /var/log/siterm-site-fe/Config-Fetcher/api.log && \
    touch /var/log/siterm-site-fe/Validator/api.log && \
    touch /var/log/siterm-site-fe/DBCleaner/api.log && \
    touch /var/log/siterm-site-fe/contentdb/api.log && \
    touch /var/log/siterm-site-fe/http-api/api.log && \
    touch /var/log/siterm-site-fe/SNMPMonitoring/api.log && \
    touch /var/log/siterm-site-fe/BGPMonitoring/api.log && \
    touch /var/log/siterm-site-fe/SenseOMonitor/api.log && \
    touch /var/log/siterm-site-fe/SlackReporter/api.log

RUN mkdir -p /opt/siterm/config && \
    mkdir -p /opt/siterm/sitermcode && \
    mkdir -p /etc/httpd/certs && mkdir -p /etc/httpd/conf.d/ && \
    mkdir -p /etc/grid-security/certificates && \
    mkdir -p /root/.ssh/

RUN chown mysql:mysql /var/log/mariadb/ && \
    chown mysql:mysql /opt/siterm/config/mysql/ && \
    chown -R apache:apache /var/log/siterm-site-fe && \
    chmod g+ws /var/log/siterm-site-fe/ && \
    chmod -R g+ws /var/log/siterm-site-fe/*

# Install all required packages
RUN yum -y install git autoconf mod_auth_openidc gettext libcurl-devel libffi-devel openssl-devel automake curl gcc libuuid-devel lm_sensors diffutils make nc pkgconfig zlib-devel python3.13 python3.13-devel python3.13-pip httpd httpd-devel mod_ssl cronie mariadb-server MariaDB-devel procps-ng redhat-rpm-config net-snmp-devel sshpass fetch-crl --allowerasing && yum clean all

# Node.js runtime for the Archify topology renderer (Archify needs Node >= 18).
# EL10 has no module streams; its default nodejs package is Node 22.
RUN yum -y install nodejs && yum clean all

# Remove ssl.conf file (siterm write's own httpd conf file)
RUN rm -f /etc/httpd/conf.d/ssl.conf

# Install all pip packages
# dnf needs the distro /usr/bin/python3; SiteRM uses 3.13 via /usr/local/bin, which is first in PATH.
RUN ln -sf /usr/bin/python3.13 /usr/local/bin/python3 && \
    python3.13 -m pip install --no-cache-dir --upgrade setuptools pip && \
    pip3 install --no-cache-dir supervisor superlance

# pip vendors pkg_resources from setuptools 70.3.0, which scanners flag, and only uses it
# for a deprecated backend. Remove it and its SBOM entry; see the script for details.
COPY build_files/usr/local/sbin/pip-drop-pkg-resources.py /usr/local/sbin/pip-drop-pkg-resources.py
RUN python3.13 /usr/local/sbin/pip-drop-pkg-resources.py

COPY build_files/etc/supervisord.conf /etc/

# Install apache prometheus exporter
COPY --from=apache-exporter-build /out/apache_exporter /usr/bin/apache_exporter

# Copy cron startup script
COPY build_files/usr/local/sbin/cron.sh /usr/local/sbin/cron.sh
RUN chmod +x /usr/local/sbin/cron.sh

# Install CA Certs
RUN rpm -i https://repo.opensciencegrid.org/osg/25-main/el10/release/x86_64/Packages/o/osg-ca-certs-1.149-1.osg25.el10.noarch.rpm
# Install InCommon Server CA 2
COPY build_files/etc/grid-security/certificates/InCommonRSAServerCA2.pem /etc/grid-security/certificates/InCommonRSAServerCA2.pem
RUN chmod 644 "/etc/grid-security/certificates/InCommonRSAServerCA2.pem" && \
    ln -s "/etc/grid-security/certificates/InCommonRSAServerCA2.pem" "/etc/grid-security/certificates/$(openssl x509 -in /etc/grid-security/certificates/InCommonRSAServerCA2.pem -noout -hash).0"

# Install crons to fetch CA Certs
COPY build_files/etc/cron.d/fetch-crl /etc/cron.d/fetch-crl
COPY build_files/etc/cron.d/fetch-crl-reboot /etc/cron.d/fetch-crl-reboot

WORKDIR /tmp
