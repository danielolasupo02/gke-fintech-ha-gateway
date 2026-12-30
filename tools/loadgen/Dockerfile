FROM golang:1.25 AS build
WORKDIR /src
COPY go.mod *.go ./
RUN go vet ./... && go test ./... && CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /loadgen .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /loadgen /loadgen
ENTRYPOINT ["/loadgen"]
