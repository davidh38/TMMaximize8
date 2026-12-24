(ns TMMaximize8.core
  (:require [ring.adapter.jetty :refer [run-jetty]]
            [lambdaisland.ornament :as o]
            [TMMaximize8.auth :as auth]
            [ring.middleware.session :refer [wrap-session]]
            [ring.middleware.params :refer [wrap-params]]
            [ring.util.response :refer [response redirect]]
            [hiccup2.core :as h]))

(o/defstyled test :a
  {:font-size "1rem"
   :color "#cff9cf"
   :text-decoration "underline"})

(o/defstyled test2 :h1
  {:font-size "2rem"
   :color "navy"})

(defn myhtml []
  (str
   (h/html
    [:html [:head
            [:style (h/raw (o/defined-styles))]]
     [:body
      (test2 "Hello World")
      (test {:href "/episodes/interceptors-concepts"} "Freebies")]])))


;(defn handler [request]
  ;{:status 200
   ;:headers {"Content-Type" "text/html"}
   ;:body (myhtml)})
;
(defn dashboard [request]
  (response "Welcome to your dashboard!"))



(defn handler [request]
  (case (:uri request)
    "/" (response "Welcome")

    "/dashboard"
    ((auth/wrap-authenticated dashboard) request)

    "/authenticated"
    (response "Authentication callback completed")

    "/logout"
    (assoc (redirect "/") :session nil)

    {:status 404 :body "Not found"}))



(defn run [{:keys [production?]}]
  (run-jetty
   (-> handler
       auth/wrap-keycloak
       wrap-session
       wrap-params)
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

