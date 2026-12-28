FROM fedora:41 AS builder

RUN echo "fastestmirror=True" >> /etc/dnf/dnf.conf \
    && echo "max_parallel_downloads=10" >> /etc/dnf/dnf.conf \
    && echo "defaultyes=True" >> /etc/dnf/dnf.conf \
    && dnf install -y 'dnf-command(builddep)' \
    && dnf --enablerepo=\*source* builddep -y libcupsfilters libppd \
    && dnf install -y \
    gcc \
    gcc-c++ \
    make \
    which \
    autoconf \
    automake \
    libtool \
    gettext-devel \
    pkgconf-pkg-config \
    git \
    cups-devel \
    libjpeg-turbo-devel \
    libpng-devel \
    libtiff-devel \
    libjxl-devel \
    libexif-devel \
    libusb1-devel \
    avahi-devel \
    gnutls-devel \
    pam-devel \
    qpdf-devel \
    poppler-devel \
    zlib-devel \
    ghostscript-devel \
    ghostscript \
    && dnf clean all

WORKDIR /build

RUN git clone --depth 1 --recurse-submodules https://github.com/OpenPrinting/libcups.git \
    && cd libcups \
    && ./configure --prefix=/usr --libdir=/usr/lib64 \
    && make -j$(nproc) \
    && make install

RUN git clone --depth 1 -b v1.4.x https://github.com/michaelrsweet/pappl.git \
    && cd pappl \
    && ./configure --prefix=/usr --libdir=/usr/lib64 --enable-libusb --with-dnssd=avahi \
    && make -j$(nproc) \
    && make install

RUN git clone --depth 1 --recurse-submodules https://github.com/michaelrsweet/pdfio.git \
    && cd pdfio \
    && ./configure --prefix=/usr --libdir=/usr/lib64 \
    && make -j$(nproc) \
    && make install

RUN git clone --depth 1 https://github.com/OpenPrinting/libcupsfilters.git \
    && cd libcupsfilters \
    && ./autogen.sh \
    && ./configure --prefix=/usr --libdir=/usr/lib64 --disable-mutool \
    && make -j$(nproc) \
    && make install

RUN git clone --depth 1 https://github.com/OpenPrinting/libppd.git \
    && cd libppd \
    && ./autogen.sh \
    && ./configure --prefix=/usr --libdir=/usr/lib64 --disable-mutool \
    && make -j$(nproc) \
    && make install

RUN git clone --depth 1 https://github.com/OpenPrinting/pappl-retrofit.git \
    && cd pappl-retrofit \
    && ./autogen.sh \
    && ./configure --prefix=/usr --libdir=/usr/lib64 \
    && make -j$(nproc) \
    && make install

COPY . /build/ghostscript-printer-app
WORKDIR /build/ghostscript-printer-app
RUN make -j$(nproc) && make install DESTDIR=/build/rootfs

FROM quay.io/fedora/fedora-minimal:41

RUN microdnf install -y \
    cups-libs \
    libusb1 \
    libpng \
    libjpeg-turbo \
    libtiff \
    libjxl \
    libexif \
    avahi-libs \
    gnutls \
    qpdf-libs \
    poppler \
    ghostscript \
    foomatic-db \
    foomatic-db-ppds \
    foomatic \
    shadow-utils \
    && microdnf clean all

COPY --from=builder /usr/lib64/libcups3* /usr/lib64/
COPY --from=builder /usr/lib64/libpappl* /usr/lib64/
COPY --from=builder /usr/lib64/libpdfio* /usr/lib64/
COPY --from=builder /usr/lib64/libcupsfilters* /usr/lib64/
COPY --from=builder /usr/lib64/libppd* /usr/lib64/
COPY --from=builder /usr/lib64/libpappl-retrofit* /usr/lib64/
COPY --from=builder /build/rootfs/ /
# The web test page uses PAPPL Retrofit's PDF, as in the Rockcraft package.
COPY --from=builder /usr/share/legacy-printer-app/testpage.pdf /usr/share/ghostscript-printer-app/testpage.pdf

RUN ldconfig

# Let the host user write through lp and inherit that group in new directories.
RUN useradd -r -u 1001 -g lp -d /var/run/ghostscript-printer-app -s /sbin/nologin printer-app \
    && mkdir -p /var/run/ghostscript-printer-app /var/spool/ghostscript-printer-app /var/lib/ghostscript-printer-app/ppd \
    && chown -R 1001:lp /var/run/ghostscript-printer-app /var/spool/ghostscript-printer-app /var/lib/ghostscript-printer-app \
    && chmod 2775 /var/run/ghostscript-printer-app /var/spool/ghostscript-printer-app \
                  /var/lib/ghostscript-printer-app /var/lib/ghostscript-printer-app/ppd

# Fedora restricts these backends to root. Keep the packaged files intact.
ENV BACKEND_DIR=/usr/libexec/ghostscript-printer-app/backend
RUN install -d -m 0755 "$BACKEND_DIR" \
    && cp -a /usr/lib/cups/backend/. "$BACKEND_DIR/" \
    && chgrp lp "$BACKEND_DIR/ipp" "$BACKEND_DIR/lpd" "$BACKEND_DIR/usb" \
    && chmod g+x "$BACKEND_DIR/ipp" "$BACKEND_DIR/lpd" "$BACKEND_DIR/usb"

USER 1001:lp
WORKDIR /var/run/ghostscript-printer-app

EXPOSE 8000

ENTRYPOINT ["/usr/bin/ghostscript-printer-app"]
CMD ["-o", "server-port=8000", "server"]
