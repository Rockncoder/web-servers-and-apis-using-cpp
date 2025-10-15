# ---- BUILD STAGE ----
FROM ubuntu:22.04 AS builder

ENV DEBIAN_FRONTEND=noninteractive

# Install build dependencies in minimal way
RUN apt-get -qq update && \
    apt-get -qq install -y --no-install-recommends \
    ca-certificates cmake make build-essential \
    libboost-dev libboost-system-dev libboost-filesystem-dev \
    libasio-dev libssl-dev libsasl2-dev pkg-config \
    git wget python3 python3-pip && \
    apt-get clean && rm -rf /var/lib/apt/lists/* && \
    update-ca-certificates

# Set environment variables for installation paths
ENV INSTALL_PREFIX=/usr/local
ENV C_DRIVER_VERSION=1.24.3
ENV CXX_DRIVER_VERSION=r3.8.1

# Build MongoDB drivers in optimized way
RUN cd /tmp && \
    # MongoDB C Driver
    wget -q https://github.com/mongodb/mongo-c-driver/releases/download/${C_DRIVER_VERSION}/mongo-c-driver-${C_DRIVER_VERSION}.tar.gz && \
    tar xzf mongo-c-driver-${C_DRIVER_VERSION}.tar.gz && \
    cd mongo-c-driver-${C_DRIVER_VERSION} && \
    mkdir cmake-build && cd cmake-build && \
    cmake -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=${INSTALL_PREFIX} .. && \
    make -j"$(nproc)" install && \
    cd /tmp && rm -rf mongo-c-driver* && \
    # MongoDB C++ Driver
    git clone --depth 1 --branch ${CXX_DRIVER_VERSION} https://github.com/mongodb/mongo-cxx-driver.git && \
    cd mongo-cxx-driver/build && \
    cmake -DCMAKE_BUILD_TYPE=Release \
          -DCMAKE_INSTALL_PREFIX=${INSTALL_PREFIX} \
          -DCMAKE_PREFIX_PATH=${INSTALL_PREFIX} \
          -DBUILD_TESTING=OFF \
          -DBSONCXX_POLY_USE_BOOST=1 .. && \
    make -j"$(nproc)" install && \
    rm -rf /tmp/mongo-cxx-driver

# Create application directory
RUN mkdir -p /app/hello_crow

# Copy the application source code
COPY hello_crow /app/hello_crow

# Build the application
WORKDIR /app/hello_crow/build
RUN cmake -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=${INSTALL_PREFIX} .. && \
    make -j"$(nproc)" && strip hello_crow

# ---- RUNTIME STAGE ----
FROM ubuntu:22.04 AS runtime

# Prevent interactive prompts
ENV DEBIAN_FRONTEND=noninteractive

# Install only essential runtime libraries
RUN apt-get -qq update && \
    apt-get -qq install -y --no-install-recommends \
    libboost-system1.74.0 libboost-filesystem1.74.0 \
    libssl3 libsasl2-2 && \
    # Cleanup everything possible
    apt-get autoremove -y && \
    apt-get autoclean && \
    rm -rf /var/lib/apt/lists/* \
           /usr/share/doc/* /usr/share/man/* \
           /usr/share/locale/* /var/cache/debconf/* \
           /tmp/* /var/tmp/* /var/log/* \
           /usr/share/common-licenses/* \
           /usr/share/info/* /usr/share/lintian/* \
           /usr/share/linda/* /usr/share/bug/*

# Copy application and libraries
COPY --from=builder /app/hello_crow/build/hello_crow /usr/local/bin/hello_crow
COPY --from=builder /usr/local/lib/libmongocxx.so.* /usr/local/lib/
COPY --from=builder /usr/local/lib/libbsoncxx.so.* /usr/local/lib/
COPY --from=builder /usr/local/lib/libmongoc-1.0.so.* /usr/local/lib/
COPY --from=builder /usr/local/lib/libbson-1.0.so.* /usr/local/lib/

# Setup runtime environment
RUN ldconfig && \
    groupadd -r appuser && useradd -r -g appuser appuser && \
    chown appuser:appuser /usr/local/bin/hello_crow

USER appuser
EXPOSE 8080
CMD ["/usr/local/bin/hello_crow"]
