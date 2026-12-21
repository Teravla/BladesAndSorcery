package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestPingCommand(t *testing.T) {
	cmd, err := parse(`{"version":"bas7-v3.4","type":"ping"}`)
	if err != nil {
		t.Fatalf("parse ping command: %v", err)
	}

	got, err := (&catalog{}).execute(nil, "user", "", cmd)
	if err != nil {
		t.Fatalf("execute ping command: %v", err)
	}
	payload, err := json.Marshal(got)
	if err != nil {
		t.Fatalf("marshal ping response: %v", err)
	}
	if string(payload) != `{"selectionRemainingMs":0,"status":"ok"}` {
		t.Fatalf("unexpected ping response: %s", payload)
	}
}

func TestAuthenticate(t *testing.T) {
	status := http.StatusOK
	body := `{"user":{"id":29789,"username":"TestHero","display_name":"Other"}}`
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-token" {
			t.Error("missing bearer credential")
		}
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	defer server.Close()
	provider := &itchProvider{client: server.Client(), url: server.URL}
	payload := map[string]any{"access_token": "test-token"}
	result, err := provider.Authenticate(context.Background(), nil, nil, nil, payload)
	if err != nil || result.GetProviderUserID() != "29789" || result.GetUsername() != "TestHero" {
		t.Fatalf("valid profile rejected: %v", err)
	}
	for _, invalid := range []string{
		body + " {}", body + strings.Repeat(" ", 65536),
		`{"user":{"id":0,"username":"hero"}}`, `{"user":{"id":"abc","username":"hero"}}`,
		`{"user":{"id":1}}`, `{"user":{"id":1,"username":" "}}`, `{"errors":["invalid"]}`, `{`,
	} {
		body = invalid
		if _, err := provider.Authenticate(context.Background(), nil, nil, nil, payload); err == nil {
			t.Errorf("accepted invalid profile %s", invalid)
		}
	}
	status = http.StatusUnauthorized
	if _, err := provider.Authenticate(context.Background(), nil, nil, nil, payload); err == nil {
		t.Error("accepted rejected credential")
	}
	if _, err := provider.Authenticate(context.Background(), nil, nil, nil, map[string]any{}); err == nil {
		t.Error("accepted missing credential")
	}
}
