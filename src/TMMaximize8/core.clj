

(ns TMMaximize8.core
  (:require [ring.adapter.jetty :refer [run-jetty]]))


(defn handler [request]
  {:status 200
   :headers {"Content-Type" "text/plain"}
   :body "Hello, World!"})



(defn run [_opts]

  (run-jetty handler {:ssl? true
                      :ssl-port 443
                      :http? false
                      :keystore-type "PKCS12"
                      :keystore "/etc/doppelkopf/keystore.p12"
                      :key-password  (System/getenv "KEYSTORE_PASSWORD")})

  (println "Hello, World!"))


