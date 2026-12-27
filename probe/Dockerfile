# Build from the repository root: docker build -f probe/Dockerfile .
FROM rust:1-alpine AS build
RUN apk add --no-cache musl-dev
WORKDIR /src
COPY schemas/ schemas/
COPY probe/ probe/
RUN cd probe && cargo build --release --locked && cp target/release/meridian-probe /meridian-probe

FROM scratch
COPY --from=build /meridian-probe /meridian-probe
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/meridian-probe"]
CMD ["serve"]
