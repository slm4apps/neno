# make test: the Neno tests (tests/ and plugins/), run by the Neno `neno` program. No Rust, nothing here touches the network.
# The program is NENO, else NENO_RELEASE_DIR/TARGET/bin/neno (the folder of tools/release/build.neno); MODEL names the model file.
.PHONY: test
test:
	@sh tests/run.sh
