# make test: the Rust tests of the shell (cargo test). Nothing here touches the network.
.PHONY: test
test:
	cd shell && cargo test
