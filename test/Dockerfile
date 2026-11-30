# Test image for test/local.sh: the "Official" workflow on a bare Ubuntu.
# Install here only what a GitHub-hosted runner has on top of the base image.
# Every build dependency comes from the steps of the workflow. Thus the replay stays
# faithful to CI.
ARG UBUNTU_VERSION=24.04
FROM ubuntu:${UBUNTU_VERSION}

ENV DEBIAN_FRONTEND=noninteractive \
    CI=true

# These packages are present on a GitHub runner:
#   perl                 for the Qt build scripts
#   xauth                for xvfb-run
#   sudo                 for the apt steps
#   python3 with PyYAML  to extract the steps from the workflow
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        perl \
        python3 \
        python3-yaml \
        sudo \
        xauth \
    && rm -rf /var/lib/apt/lists/*

COPY gen_steps.py entrypoint.sh /opt/wk-test/
ENTRYPOINT ["/opt/wk-test/entrypoint.sh"]
