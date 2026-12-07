IMAGE      ?= localhost/fakefish-jetkvm
TAG        ?= latest
CORE_IMAGE ?= localhost/fakefish-core:latest
# Extra flags for podman build. --pull=never stops podman from replacing a core you have just
# built locally with an older one of the same name from a registry.
BUILD_FLAGS ?=
GO_IMAGE   ?= docker.io/library/golang:1.24

.PHONY: build test test-go test-scripts jetkvmctl

## Build the provider image. Build the core first: `make -C ../fakefish-ipmi core`.
build:
	podman build --network host $(BUILD_FLAGS) -f Containerfile --build-arg CORE_IMAGE=$(CORE_IMAGE) --build-arg GO_IMAGE=$(GO_IMAGE) -t $(IMAGE):$(TAG) .

## All tests. None of them needs a device.
test: test-go test-scripts

test-go:
	go vet ./... && go test ./...

## A local jetkvmctl for use by hand: bin/jetkvmctl (git-ignored).
jetkvmctl:
	CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' -o bin/jetkvmctl ./cmd/jetkvmctl

## Script tests with a stand-in for jetkvmctl (no device needed).
test-scripts:
	tests/run.sh

## Push to a registry:  make push REGISTRY=registry.example.com/org   (podman login first)
push:
	@test -n "$(REGISTRY)" || { echo "set REGISTRY=<registry>/<org>"; exit 1; }
	podman tag $(IMAGE):$(TAG) $(REGISTRY)/fakefish-jetkvm:$(TAG)
	podman push $(REGISTRY)/fakefish-jetkvm:$(TAG)
