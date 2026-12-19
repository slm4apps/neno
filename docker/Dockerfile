# A Neno program in an empty image: one static file and nothing else (no shell, no libraries, no package manager).
#
# 1. Build the program for the image's machine, in the folder you will use as the build context:
#      neno build app.neno --target linux-x86   -o app      # for docker --platform linux/amd64
#      neno build app.neno --target linux-arm64 -o app      # for docker --platform linux/arm64
# 2. Build and run the image:
#      docker build --platform linux/amd64 -t myapp -f docker/Dockerfile .
#      docker run --rm -p 8080:8080 -v myapp-data:/data myapp
#
# PROGRAM is the file made in step 1. PORT is the port the program listens on; it is passed to the program
# as NENO_PORT, so it wins over the number in the source. Both can be changed with --build-arg.
FROM scratch
ARG PROGRAM=app
ARG PORT=8080
COPY ${PROGRAM} /app
# The program keeps its tables in store.log in its working folder: mount a volume on /data to keep them.
WORKDIR /data
ENV NENO_PORT=${PORT}
EXPOSE ${PORT}
ENTRYPOINT ["/app"]
