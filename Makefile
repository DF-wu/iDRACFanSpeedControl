.PHONY: test test-docs test-container test-image validate validate-example tui monitor monitor-demo docker-build

LOCAL_IMAGE ?= idrac-fan-control:local
TEST_COMMANDS = bash -n src/FanControlWithEsxiSmart.sh && \
	bash -n src/setIdracFanSpeed.sh && \
	bash -n src/fan-control-config.sh && \
	bash -n src/fan-control-tui.sh && \
	bash -n src/fan-control-monitor.sh && \
	bash tests/fan-control.test.sh && \
	bash tests/tui.test.sh && \
	bash tests/monitor.test.sh

test:
	$(TEST_COMMANDS)

test-docs:
	python3 tests/check-docs.py

test-container: docker-build
	$(MAKE) test-image

test-image:
	docker run --rm --network none --volume "$(CURDIR):/workspace:ro" \
		--workdir /workspace --entrypoint env "$(LOCAL_IMAGE)" \
		-u FAN_CONTROL_CONTAINER -u FAN_CONTROL_CONFIG bash -ec '$(TEST_COMMANDS)'
	docker run --rm --network none \
		-e DRY_RUN=true -e IDRAC_IP=10.0.0.10 -e IDRAC_PASSWORD=test \
		"$(LOCAL_IMAGE)" manual 35
	docker run --rm --network none "$(LOCAL_IMAGE)" monitor --demo --once
	bash tests/container-image.test.sh "$(LOCAL_IMAGE)"
	bash tests/docker-stop.test.sh "$(LOCAL_IMAGE)"
	bash tests/controller-lifecycle.test.sh "$(LOCAL_IMAGE)"
	bash tests/truenas-compose.test.sh "$(LOCAL_IMAGE)"

validate:
	@test -f .env || { echo "Missing .env; run 'make tui' first" >&2; exit 1; }
	docker compose run --rm --no-deps \
		--volume "$(CURDIR)/src:/fan-control-dev:ro" \
		--entrypoint /fan-control-dev/FanControlWithEsxiSmart.sh \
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
