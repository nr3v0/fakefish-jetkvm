# FakeFish for JetKVM. Builds FROM the shared core (fakefish-ipmi: `make core`) and adds the
# JetKVM scripts and jetkvmctl, a small static Go client built here from cmd/jetkvmctl.
ARG CORE_IMAGE=localhost/fakefish-core:latest
ARG GO_IMAGE=docker.io/library/golang:1.27

# The Go stage runs on the build host's architecture and cross-compiles for the target.
FROM --platform=$BUILDPLATFORM ${GO_IMAGE} AS build
ARG TARGETOS TARGETARCH
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd cmd
RUN CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} go build -trimpath -ldflags='-s -w' -o /jetkvmctl ./cmd/jetkvmctl

FROM ${CORE_IMAGE}
USER 0
RUN dnf -y install openssh-clients && dnf clean all && rm -rf /var/cache/dnf
COPY --from=build /jetkvmctl /opt/fakefish/bin/jetkvmctl
COPY jetkvm_scripts/ /opt/fakefish/custom_scripts/
RUN chmod 755 /opt/fakefish/custom_scripts/*.sh /opt/fakefish/bin/jetkvmctl && \
    chown -R 1024 /opt/fakefish
# poweron.sh / restart.sh may play a boot-menu macro, which outlasts the core's 60 s default.
ENV FAKEFISH_SCRIPT_TIMEOUT=180
USER 1024
