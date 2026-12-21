FROM ubuntu:24.04 AS frr-build

ARG DEBIAN_FRONTEND=noninteractive
ARG FRR_VERSION=10.4.5
ARG FRR_SHA256=46187cfcfecb44b378e7fac994138cd62bd93f646a734cf40a7bbf6d2e346caf

# FRR build requirements (FRR's Ubuntu build guide), with recommends so configure finds grpc. They stay in this stage only.
RUN apt-get update && apt-get install -y \
            autoconf automake bison build-essential ca-certificates cmake curl flex \
            git gnupg install-info libc-ares-dev libcap-dev libelf-dev libgrpc++-dev \
            libgrpc-dev libjson-c-dev liblua5.3-dev libpam0g-dev libpcre2-dev \
            libprotobuf-c-dev libreadline-dev libsnmp-dev libsqlite3-dev libssl-dev \
            libtool lsb-release lua5.3 make perl pkg-config protobuf-c-compiler \
            protobuf-compiler-grpc python3-dev python3-sphinx texinfo && \
    mkdir -p /etc/apt/keyrings && \
    curl -fsS -o /etc/apt/keyrings/frrouting.gpg https://deb.frrouting.org/frr/keys.gpg && \
    echo deb '[signed-by=/etc/apt/keyrings/frrouting.gpg]' https://deb.frrouting.org/frr \
        "$(lsb_release -s -c)" "frr-stable" > /etc/apt/sources.list.d/frr.list && \
    apt-get update && apt-get install -y librtr-dev libyang2-dev && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /build
RUN curl -fsSL -o frr.tar.gz "https://github.com/FRRouting/frr/archive/refs/tags/frr-${FRR_VERSION}.tar.gz" && \
    echo "${FRR_SHA256}  frr.tar.gz" | sha256sum -c - && \
    tar -xzf frr.tar.gz && mv "frr-frr-${FRR_VERSION}" frr

# --enable-gcov is gone: coverage builds write .gcda files into the build tree, which the runtime stage does not have.
RUN cd frr && \
    ./bootstrap.sh && \
    ./configure \
       --prefix=/usr \
       --sysconfdir=/etc \
       --localstatedir=/var \
       --sbindir=/usr/lib/frr \
       --enable-dev-build \
       --enable-mgmtd-test-be-client \
       --enable-rpki \
       --enable-sharpd \
       --enable-multipath=256 \
       --enable-user=frr \
       --enable-group=frr \
       --enable-config-rollbacks \
       --enable-grpc \
       --enable-protobuf \
       --enable-vty-group=frrvty \
       --enable-snmp \
       --enable-scripting \
       --with-pkg-extra-version=-my-manual-build && \
    make -j "$(nproc)" && \
    make install DESTDIR=/frr-root

# ===========================================================================
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive

# Runtime only: FRR's shared libraries, the tools the supervisor scripts call, sshd for SiteRM.
RUN apt-get update && apt-get upgrade -y && \
    apt-get install -y --no-install-recommends \
            apt-transport-https ca-certificates curl gnupg lsb-release && \
    mkdir -p /etc/apt/keyrings && \
    curl -fsS -o /etc/apt/keyrings/frrouting.gpg https://deb.frrouting.org/frr/keys.gpg && \
    echo deb '[signed-by=/etc/apt/keyrings/frrouting.gpg]' https://deb.frrouting.org/frr \
        "$(lsb_release -s -c)" "frr-stable" > /etc/apt/sources.list.d/frr.list && \
    apt-get update && apt-get install -y --no-install-recommends \
            ethtool iproute2 iptables iputils-ping kmod net-tools openssh-server sudo \
            supervisor tcpdump \
            python3 python3-pip python3-requests python3-xmltodict python3-yaml \
            libc-ares2 libcap2 libelf1t64 libgrpc++1.51t64 libjson-c5 liblua5.3-0 \
            libpam0g libpcre2-8-0 libprotobuf-c1 libreadline8t64 librtr0t64 libsnmp40t64 \
            libsqlite3-0 && \
    # libyang2 comes from the FRR repo (2.1.128), the version FRR was built against; Ubuntu's libyang2t64 is too old.
    apt-get install -y --no-install-recommends libyang2 && \
    rm -rf /var/lib/apt/lists/*

RUN curl -fsSL -o /tmp/exabgp.tar.gz https://github.com/Exa-Networks/exabgp/archive/0659057837cd6c6351579e9f0fa47e9fb7de7311.tar.gz && \
    echo "ce0a2a1c9e058e635f72854e8a41364b86b9beaaedd9580578b0347bda64c74e  /tmp/exabgp.tar.gz" | sha256sum -c - && \
    python3 -m pip install --no-cache-dir --break-system-packages /tmp/exabgp.tar.gz && \
    rm -f /tmp/exabgp.tar.gz

ARG UID=1010
RUN groupadd -r -g 92 frr && \
      groupadd -r -g 85 frrvty && \
      adduser --system --ingroup frr --home /home/frr \
              --gecos "FRR suite" -u $UID --shell /bin/bash frr && \
      usermod -a -G frrvty frr && \
      useradd -d /var/run/exabgp/ -s /bin/false exabgp && \
      echo 'frr ALL = NOPASSWD: ALL' | tee /etc/sudoers.d/frr && \
      mkdir -p /home/frr && chown frr:frr /home/frr

# ===========================================================================
# This part is for VPP installation, mostly copy of vpp-standalone Dockerfile
WORKDIR /vpp
RUN curl -s https://packagecloud.io/install/repositories/fdio/release/script.deb.sh | bash
RUN apt-get update && apt-get install -y vpp vpp-plugin-core vpp-plugin-devtools vpp-plugin-dpdk python3-vpp-api vpp-dbg vpp-dev && rm -rf /var/lib/apt/lists/*
RUN mkdir -p /var/log/vpp

COPY etc/supervisor/conf.d/supervisord.conf /etc/supervisor/conf.d/supervisord.conf
COPY etc/supervisor/supervisord.conf /etc/supervisor/supervisord.conf
COPY root/run.sh /root/run.sh
COPY root/default-route.sh /root/default-route.sh
COPY root/run-monitoring.sh /root/run-monitoring.sh
COPY root/vppmonpy.py /root/vppmonpy.py
RUN chmod +x /root/run.sh /root/default-route.sh /root/run-monitoring.sh
COPY etc/vpp/startup.conf-template /etc/vpp/startup.conf-template
COPY etc/vpp/startup.gate /etc/vpp/startup.gate

# ===========================================================================
# FRR built in the frr-build stage
COPY --from=frr-build /frr-root/ /
# Fail the build if a runtime library FRR links against is missing or too old.
RUN ldconfig && \
    if find /usr/lib/frr /usr/bin/vtysh /usr/lib/libfrr* -type f -exec ldd {} + 2>/dev/null | grep 'not found'; then exit 1; fi && \
    /usr/lib/frr/zebra --version && /usr/lib/frr/bgpd --version && /usr/lib/frr/staticd --version && /usr/lib/frr/mgmtd --version
COPY usr/lib/frr/docker-start /usr/lib/frr/docker-start
RUN mkdir -p /var/log/frr /var/run/frr /etc/frr/ /var/lib/frr/ && chown frr:frr /var/log/frr /var/run/frr /var/lib/frr/ /etc/frr/
COPY --chown=frr:frr etc/frr/daemons /etc/frr/daemons

# Allow SiteRM to access the container
RUN mkdir -p /var/run/sshd

COPY root/run-sshd.sh /root/run-sshd.sh
RUN chmod +x /root/run-sshd.sh

CMD ["/usr/bin/supervisord", "-c", "/etc/supervisor/supervisord.conf"]
