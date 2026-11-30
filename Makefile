.PHONY: test test-container validate validate-example tui monitor monitor-demo docker-build

LOCAL_IMAGE ?= idrac-fan-control:local
TEST_COMMANDS = bash -n src/FanControlWithEsxiSmart.sh && \
	bash -n src/setIdracFanSpeed.sh && \
	bash -n src/fan-control-tui.sh && \
	bash -n src/fan-control-monitor.sh && \
	bash tests/fan-control.test.sh && \
	bash tests/tui.test.sh && \
	bash tests/monitor.test.sh

test:
	$(TEST_COMMANDS)

test-container: docker-build
	docker run --rm --network none --volume "$(CURDIR):/workspace:ro" \
		--workdir /workspace --entrypoint bash "$(LOCAL_IMAGE)" -ec '$(TEST_COMMANDS)'
	docker run --rm --network none \
		-e DRY_RUN=true -e IDRAC_IP=10.0.0.10 -e IDRAC_PASSWORD=test \
		"$(LOCAL_IMAGE)" manual 35
	docker run --rm --network none "$(LOCAL_IMAGE)" monitor --demo --once
	bash tests/docker-stop.test.sh "$(LOCAL_IMAGE)"

validate:
	@test -f .env || { echo "Missing .env; run 'make tui' first" >&2; exit 1; }
	docker compose run --rm --no-deps \
		--volume "$(CURDIR)/src/FanControlWithEsxiSmart.sh:/usr/local/bin/fan-control-dev.sh:ro" \
		--entrypoint /usr/local/bin/fan-control-dev.sh \
		idrac-fan-control validate

validate-example:
	DRY_RUN=true OPERATION_MODE=auto TEMPERATURE_SOURCES=idrac \
	IDRAC_IP=10.0.0.10 IDRAC_ID=root IDRAC_PASSWORD=test \
	src/FanControlWithEsxiSmart.sh validate

tui:
	src/fan-control-tui.sh

monitor:
	@src/fan-control-tui.sh --monitor

monitor-demo:
	@src/fan-control-monitor.sh --demo

docker-build:
	docker build -t "$(LOCAL_IMAGE)" .
