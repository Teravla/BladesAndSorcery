FROM registry.heroiclabs.com/heroiclabs/nakama-pluginbuilder:3.41.0 AS builder

WORKDIR /backend
COPY server/go.mod server/go.sum ./
RUN go mod download
COPY server/*.go ./
COPY models /models
RUN go vet ./... && go test ./... && go build --trimpath --buildmode=plugin -o /backend/bas7.so .

FROM registry.heroiclabs.com/heroiclabs/nakama:3.41.0
COPY --from=builder /backend/bas7.so /nakama/data/modules/bas7.so

COPY --from=builder /models /models
