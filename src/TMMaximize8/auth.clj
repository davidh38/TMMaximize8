(ns TMMaximize8.auth
  (:require
   [ring.util.codec :refer [form-encode]]
   [ring.middleware.oauth2 :refer [wrap-oauth2]]
   [ring.util.response :refer [redirect]])
  (:import
   [ring.util.codec :refer [form-encode]]
   [com.nimbusds.jwt SignedJWT]
   [com.nimbusds.jose JWSAlgorithm]
   [com.nimbusds.oauth2.sdk.id Issuer ClientID]
   [com.nimbusds.openid.connect.sdk.validators IDTokenValidator]
   [java.net URL]))

(def issuer        (System/getenv "KEYCLOAK_ISSUER"))
(def client-id (System/getenv "KEYCLOAK_CLIENT_ID"))
(def app-url   (System/getenv "APP_URL"))

(def config
  {:keycloak
   {:authorize-uri
    (str issuer "/protocol/openid-connect/auth")

    :access-token-uri
    (str issuer "/protocol/openid-connect/token")

    :client-id      (System/getenv "KEYCLOAK_CLIENT_ID")
    :client-secret (System/getenv "KEYCLOAK_CLIENT_SECRET")
    :scopes ["openid" "profile" "email"]
    :pkce? true
    :launch-uri "/login"
    :redirect-uri "/callback"
    :landing-uri "/authenticated"}})

(defn logout [request]
  (let [id-token (get-in request [:oauth2/access-tokens :keycloak :id-token])
        params   (cond-> {"client_id" client-id
                          "post_logout_redirect_uri" (str app-url "/")}
                   id-token (assoc "id_token_hint" id-token))]
    (assoc (redirect (str issuer "/protocol/openid-connect/logout?"
                          (form-encode params)))
           :session nil)))

(defn wrap-keycloak [handler]
  (wrap-oauth2 handler config))

(defn wrap-authenticated [handler]
  (fn [request]
    (if (get-in request [:session :identity])
      (handler request)
      (redirect "/login"))))