(ns TMMaximize8.auth
  (:require
   [ring.middleware.oauth2 :refer [wrap-oauth2]]
   [ring.util.response :refer [redirect]])
  (:import
   [com.nimbusds.jwt SignedJWT]
   [com.nimbusds.jose JWSAlgorithm]
   [com.nimbusds.oauth2.sdk.id Issuer ClientID]
   [com.nimbusds.openid.connect.sdk.validators IDTokenValidator]
   [java.net URL]))

(def issuer
  "https://mmm.doppelkopf.me:8443/realms/doppelkopf")

(def config
  {:keycloak
   {:authorize-uri
    (str issuer "/protocol/openid-connect/auth")

    :access-token-uri
    (str issuer "/protocol/openid-connect/token")

    :client-id "doppelkopf-web"
    :client-secret (System/getenv "KEYCLOAK_CLIENT_SECRET")
    :scopes ["openid" "profile" "email"]
    :pkce? true
    :launch-uri "/login"
    :redirect-uri "/callback"
    :landing-uri "/authenticated"}})

(defn wrap-keycloak [handler]
  (wrap-oauth2 handler config))

(defn wrap-authenticated [handler]
  (fn [request]
    (if (get-in request [:session :identity])
      (handler request)
      (redirect "/login"))))