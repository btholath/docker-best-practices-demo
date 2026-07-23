package main

import (
	"encoding/json"
	"log"
	"net/http"
)

func indexHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{
		"service": "go-server",
		"message": "tiny multi-stage image with a working HEALTHCHECK",
	})
}

func healthzHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"status": "ok"})
}

func main() {
	http.HandleFunc("/", indexHandler)
	http.HandleFunc("/healthz", healthzHandler)
	log.Println("go-server listening on :8090")
	log.Fatal(http.ListenAndServe(":8090", nil))
}
