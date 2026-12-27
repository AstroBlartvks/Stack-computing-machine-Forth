FROM verilator/verilator:latest

USER root

RUN apt-get update && \
    apt-get install -y \
        curl ca-certificates gnupg \
        python3-venv \
        python3-dev \
        git \
        git-flow \
        build-essential \
    && curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs \
    && rm -rf /var/lib/apt/lists/*

RUN python3 -m venv /opt/venv

ENV PATH="/opt/venv/bin:${PATH}"
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

RUN python -m pip install cocotb==2.0.1 pytest pyserial

WORKDIR /work

ENTRYPOINT []
CMD ["sleep", "infinity"]