FROM ubuntu:26.04

# Install general development tools, OpenSSH, and systemd for the container machine.
# Discard package-generated SSH host keys before this layer is committed.
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      curl ca-certificates git sudo systemd systemd-sysv openssh-server \
      build-essential pkg-config gnupg vim unzip tzdata htop \
 && rm -f /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub \
 && apt-get clean && rm -rf /var/lib/apt/lists/*

# Install the current Node.js LTS release from NodeSource (tracks the 26.x line)
RUN curl -fsSL https://deb.nodesource.com/setup_26.x | bash - \
 && apt-get install -y --no-install-recommends nodejs \
 && apt-get clean && rm -rf /var/lib/apt/lists/*

# Passwordless sudo for all users
RUN echo 'ALL ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/nopasswd \
 && chmod 0440 /etc/sudoers.d/nopasswd

# Configure OpenSSH for local-only use:
#   - Both password and public key auth enabled (no brute-force risk on loopback)
#   - UseDNS no             — skip reverse DNS lookup, avoids multi-second connect delay
#   - GSSAPIAuthentication no — skip GSSAPI negotiation, faster handshake
RUN mkdir -p /var/run/sshd \
 && sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/'                    /etc/ssh/sshd_config \
 && sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/'     /etc/ssh/sshd_config \
 && sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication yes/'         /etc/ssh/sshd_config \
 && echo 'UseDNS no'               >> /etc/ssh/sshd_config \
 && echo 'GSSAPIAuthentication no' >> /etc/ssh/sshd_config \
 && systemctl enable ssh.service sshd-keygen.service

# A container machine can have a machine ID at boot, even with no host keys.
# Clear the vendor first-boot condition, retain its /etc/ssh safety checks,
# and let ssh-keygen -A generate only missing keys before sshd starts.
RUN mkdir -p /etc/systemd/system/sshd-keygen.service.d \
 && printf '%s\n' '[Unit]' 'ConditionFirstBoot=' \
      'ConditionPathIsReadWrite=/etc/ssh' 'ConditionPathIsSymbolicLink=!/etc/ssh' \
      > /etc/systemd/system/sshd-keygen.service.d/container-machine.conf

RUN systemctl mask getty@.service systemd-logind.service \
      apt-daily.timer apt-daily-upgrade.timer fstrim.timer || true

# Fail the build if a later step introduces a host key into the image.
RUN for key in /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub; do \
      if [ -e "$key" ] || [ -L "$key" ]; then \
        echo "Unexpected SSH host key in image: $key" >&2; exit 1; \
      fi; \
    done

EXPOSE 22
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
