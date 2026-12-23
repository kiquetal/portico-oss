# Login for humans with oauth2-proxy

Two different problems need two different mechanisms. Humans get a browser login
(oauth2-proxy, cookie session). Machines send a bearer token, validated at the
Gateway. Do not route machine traffic through the login proxy.

## Rules the generated manifest follows

1. `/oauth2/*` must not sit behind authentication, or the callback loops forever.
2. Set `--reverse-proxy=true` and an explicit `--redirect-url`, or the redirect
   is built as `http://` behind TLS termination.
3. Keep the client secret and cookie secret out of Git. Create the Secret out of
   band, or use External Secrets or SOPS.
4. Add a NetworkPolicy so only the proxy and the Gateway can reach the app.
   Without it, any pod can forge the `X-Auth-Request-*` headers.
5. A request with no token should get `401`, not a redirect, on API routes.

## One proxy per service vs shared

Per service: isolated cookies and redirect URIs, but N secrets to rotate and N
Deployments to pay for. Shared: one place to operate, but one blast radius.
`new-service.sh` generates per-service proxies because it keeps a service's
PR self-contained. Revisit when the number of services makes rotation painful.
