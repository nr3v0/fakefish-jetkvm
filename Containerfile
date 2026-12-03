# FakeFish for JetKVM. Builds FROM the shared core (fakefish-ipmi: `make core`) and adds the
# JetKVM scripts and jetkvmctl, a small static Go client built here from cmd/jetkvmctl.
ARG CORE_IMAGE=localhost/fakefish-core:latest
ARG GO_IMAGE=docker.io/library/golang:1.24

FROM ${GO_IMAGE} AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd cmd
COPY internal internal
RUN CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o /jetkvmctl ./cmd/jetkvmctl

FROM ${CORE_IMAGE}
USER 0
RUN dnf -y install openssh-clients && dnf clean all && rm -rf /var/cache/dnf
COPY --from=build /jetkvmctl /opt/fakefish/bin/jetkvmctl
COPY jetkvm_scripts/ /opt/fakefish/custom_scripts/
RUN mkdir -p /opt/fakefish/.ssh && chmod 700 /opt/fakefish/.ssh && \
    chmod 755 /opt/fakefish/custom_scripts/*.sh /opt/fakefish/bin/jetkvmctl && \
    chown -R 1024 /opt/fakefish
# poweron.sh / restart.sh may play a boot-menu macro, which outlasts the core's 60 s default.
ENV FAKEFISH_SCRIPT_TIMEOUT=180
USER 1024
ENTRYPOINT ["/opt/fakefish/custom_scripts/docker-entrypoint.sh"]
