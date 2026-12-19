# Running a Neno program in Docker

A built Neno program is one static file. It needs no shell, no libraries and no package manager, so
the Docker image can be empty apart from that file. The image is about one megabyte and has nothing
in it to patch.

The pattern is in `docker/Dockerfile`: start from `scratch`, copy the one file, expose the port, set
the file as the entry point.

## Build the image

Build the program for the machine the image will run on, then build the image next to it.

```
neno build app.neno --target linux-x86 -o app
docker build --platform linux/amd64 -t myapp -f docker/Dockerfile .
```

For an ARM server, or a Mac with Apple silicon running Linux containers, use the arm64 target:

```
neno build app.neno --target linux-arm64 -o app
docker build --platform linux/arm64 -t myapp -f docker/Dockerfile .
```

Use `--target` when you are on a Mac. The plain build makes a macOS program, and that cannot run in a
Linux container.

The Dockerfile has two settings, both changed with `--build-arg`: `PROGRAM` (the file name, `app` by
default) and `PORT` (`8080` by default). The port is given to the program as `NENO_PORT`, so it wins
over the number in the source file.

## Run it

```
docker run --rm -p 8080:8080 -v myapp-data:/data myapp
```

- The program keeps its tables in `store.log` in its working folder, which is `/data` in the image.
  The volume keeps that file when the container is replaced. Without a volume the data is gone when
  the container is removed.
- The program listens on all addresses inside the container (`NENO_HOST` picks one address if you
  need that). Choose who can reach it with the `-p` option, for example `-p 127.0.0.1:8080:8080` for
  this machine only.
- Settings such as `NENO_SECRET` are passed with `-e`. Give a secret from a file or a secret store,
  not typed into a command that stays in your shell history.
- The program is the only process in the container. If `docker stop` takes ten seconds, add `--init`
  to `docker run`.

## How the two images differ

The arm64 program is the one the model writes directly. The x86-64 program is converted: the model
writes the arm64 operations, and the shell writes each of them again as the fixed x86-64 instruction
group for that operation. It chooses nothing and changes nothing. A program that uses an operation
with no x86-64 group is refused with a message that names the operation. Nothing is built by
guessing.

## Limits

- The image has no shell, so `docker exec` has nothing to run. Read the output with `docker logs`.
- A program that serves a folder of files reads it from its working folder, so add
  `COPY public /data/public` to the Dockerfile. A volume mounted on `/data` hides that folder until
  you put the files in the volume. This case has not been tested in Docker yet.
