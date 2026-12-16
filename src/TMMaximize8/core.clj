

(ns TMMaximize8.core
  (:require [ring.adapter.jetty :refer [run-jetty]]
            [hiccup2.core :as h]))



(defn myhtml []
  (str
   (h/html
    [:html [:head]
     [:body
      [:h1 "Hello World"]]])))

(defn handler [request]
  {:status 200
   :headers {"Content-Type" "text/html"}
   :body (myhtml)})



(defn run [{:keys [production?]}]
  (run-jetty
   handler
   (if production?
     {:ssl? true
      :ssl-port 443
      :http? false
      :keystore-type "PKCS12"
      :keystore "/etc/doppelkopf/keystore.p12"
      :key-password (System/getenv "KEYSTORE_PASSWORD")}
     {:host "127.0.0.1"
      :port 8080
      :ssl? false
      :http? true})))



