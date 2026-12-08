IMAGE      ?= localhost/fakefish-jetkvm
TAG        ?= latest
CORE_IMAGE ?= localhost/fakefish-core:latest
# Extra flags for podman build. --pull=never stops podman from replacing a core you have just
# built locally with an older one of the same name from a registry.
BUILD_FLAGS ?=
# The release number of this repository (semantic versioning; see CHANGELOG.md). It is written
# into the image as a label, and a release pushes the image as v$(VERSION) as well as latest.
VERSION    := $(shell cat VERSION)
VERSION_LABEL := --label org.opencontainers.image.version=$(VERSION)
# PLATFORM=linux/arm64 builds for another architecture (needs qemu-user-static on the build host).
PLATFORM   ?=
PLATFORM_FLAG := $(if $(PLATFORM),--platform $(PLATFORM))
GO_IMAGE   ?= docker.io/library/golang:1.27

.PHONY: help build test test-go test-scripts jetkvmctl push version

help: ## List the targets
	@grep -hE '^[a-z0-9-]+:.*## ' $(MAKEFILE_LIST) | sed -E 's/:.*## /\t/' | sort | awk -F'\t' '{printf "  %-14s %s\n", $$1, $$2}'

version: ## Print the release number (the VERSION file)
	@echo $(VERSION)

build: ## Build the provider image. Build the core first: `make -C ../fakefish-ipmi core`.
	podman build --network host $(PLATFORM_FLAG) $(VERSION_LABEL) $(BUILD_FLAGS) -f Containerfile --build-arg CORE_IMAGE=$(CORE_IMAGE) --build-arg GO_IMAGE=$(GO_IMAGE) -t $(IMAGE):$(TAG) .

test: test-go test-scripts ## All tests. None of them needs a device.

test-go:
	go vet ./... && go test ./...

jetkvmctl: ## A local jetkvmctl for use by hand: bin/jetkvmctl (git-ignored).
	CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o bin/jetkvmctl ./cmd/jetkvmctl

test-scripts: ## Script tests with a stand-in for jetkvmctl (no device needed).
	tests/run.sh

push: ## Push to a registry:  make push REGISTRY=registry.example.com/org   (podman login first)
	@test -n "$(REGISTRY)" || { echo "set REGISTRY=<registry>/<org>"; exit 1; }
	podman tag $(IMAGE):$(TAG) $(REGISTRY)/fakefish-jetkvm:$(TAG)
	podman push $(REGISTRY)/fakefish-jetkvm:$(TAG)

# Running it: Quadlet user units (render, diff, install, uninstall, status) or throw-away containers (run, stop).
PROVIDER := jetkvm
include quadlet.mk
