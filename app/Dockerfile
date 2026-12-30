FROM golang:1.25 AS build
WORKDIR /src
COPY go.mod *.go ./
RUN go vet ./... && go test ./... && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /gateway .

# No shell or package manager in the final image. Runs as uid 65532.
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /gateway /gateway
ENTRYPOINT ["/gateway"]
