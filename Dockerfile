FROM registry.heroiclabs.com/heroiclabs/nakama-pluginbuilder:3.41.0 AS builder

WORKDIR /backend
COPY go.mod go.sum ./
RUN go mod download
COPY *.go ./
RUN go test ./... && go build --trimpath --buildmode=plugin -o /backend/itchio.so .

FROM registry.heroiclabs.com/heroiclabs/nakama:3.41.0
COPY --from=builder /backend/itchio.so /nakama/data/modules/itchio.so
