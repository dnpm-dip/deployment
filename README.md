# DIP: Deployment/Operation Instructions

[![main](https://github.com/dnpm-dip/deployment/actions/workflows/main.yml/badge.svg)](https://github.com/dnpm-dip/deployment/actions/workflows/main.yml)


## Pre-requisites

* Recommended VM properties:
    * OS: Linux
    * RAM: min. 8 GB
    * CPU cores: min. 4
    * Disk: min. 20 GB
* Docker / Docker Compose

### Certificates

This deployment comes with dummy SSL certificates to be runnable out-of-the-box for testing purposes, but for production you'll need:

* DFN Server Certificate issued for your DNPM:DIP node's FQDN
* In case your site is to be connected to the "NGINX Broker" as part of the cross-site communication setup: Client Certificate issued by DNPM CA (see [here](https://ibmi-ut.atlassian.net/wiki/spaces/DAM/pages/2590714/Zertifikat-Verwaltung#Zertifikat-Verwaltung-BeantragungeinesClient-Zertifikats) for instructions to request one (Confluence login required))



## System Overview

![System Overview](System_Overview.png)


## Quick start / Test setup

- Pull this repository
- Run `./init.sh`
- Run `docker compose up`

This starts the components with the system's NGINX proxy running on `localhost:80`and `localhost:443` with the provided dummy SSL certificate.


Default login credentials: `admin / start123`


## Detailed Set-up

### Template Files 

Templates are provided for all configuration files.

- `./certs/*.template.*`
- `./backend-config/*.template.*`
- `./nginx/sites-available/*.template.*`
- `./nginx/sites-available-authup/*.template.*` and `./authup/site.template.yaml` (only used with [client certificates checked by Authup](#client-certificates-checked-by-authup))
- `.env.template`

The provided `init.sh` script creates non-template copies of these for you to adapt locally, e.g. `./backend-config/config.template.xml -> ./backend-config/config.xml`. 

> ⚠️ **WARNING**
> 
> Please avoid making local changes to the versioned files in this repo (e.g. `docker-compose.yml`, `nginx.conf` or all `*.template.*`) 
> to avoid conflicts upon subsequent pulls on the repository. 
> All necessary configurations should rather occur via the non-versioned, non-template copies of respective files.


The following sections describe the meaning and necessary adaptations to the respective configuration files for customization of the setup.


-------
### Docker Compose Environment

Basic configuration occurs via environment variables in file `.env`.

| Variable                  |   Mandatory   | Use/Meaning                                                                                                                                                                                                                                                |
|---------------------------|:-------------:|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `BASE_URL`                |      ✔️       | The base URL to your local DNPM:DIP node. In a production set-up, the hostname of the proxy behind which the components run (see below).                                                                                                                   |
| `BACKEND_LOCAL_SITE`      |      ✔️       | Your Site, in format `{Site-ID}:{Site-name}`, e.g. `UKT:Tübingen` (see [here](https://ibmi-ut.atlassian.net/wiki/spaces/DAM/pages/2613900/DNPM+DIP+-+Broker-Verbindungen) for the overview list of Site IDs and names in DNPM (Confluence Login required)) |
| `HTTPS_PORT`              |      ❌     | HTTPS Port of the NGINX reverse proxy (see below)                                                                                                                                                                                                          |
| `HTTP_PORT`               |      ❌     | HTTP Port of the NGINX reverse proxy (see below)                                                                                                                                                                                                           |
| `PULL_POLICY`             |      ❌     | docker compose [pull policy](https://docs.docker.com/reference/compose-file/services/#pull_policy)                                                                                                                                                                                                                         |
| `AUTHUP_SECRET`           |      ❌     | Password of the Authup `admin` user                                                                                                                                                                                                                        |
| `MYSQL_ROOT_PASSWORD`     |      ❌     | Password of the MySQL DB used in Authup                                                                                                                                                                                                                    |
| `BACKEND_CONNECTOR_TYPE`  |      ❌     | Set to one of { `broker`, `peer2peer` } to specify the desired connector type (see below)                                                                                                                                                                  | 
| `BACKEND_RD_RANDOM_DATA`  |      ❌     | Set to a positive integer to activate in-memory generation of Rare Diseases (RD) random data (for test purposes)                                                                                                                                           |
| `BACKEND_MTB_RANDOM_DATA` |      ❌     | Set to a positive integer to activate in-memory generation of Mol. Tumor Board (MTB) random data (for test purposes)                                                                                                                                       |
| `BACKEND_HGNC_GENESET_URL`|      ❌     | The DNPM:DIP application needs the [Complete HGNC Gene Set (JSON)](https://genenames.org/download/). By default, the official URL will be used to attempt downloading it, but in case this URL is not accessible from your setup infrastructure, you can override the default value e.g. to provide the URL of a proxy. See [details below](https://github.com/dnpm-dip/deployment?tab=readme-ov-file#hgnc-gene-set-provision)| 
| `PORTAL_IMAGE_TAG`        |      ❌     | Used to override the default tag for the `portal` docker image |
| `BACKEND_IMAGE_TAG`       |      ❌     | Used to override the default tag for the `backend` docker image |
| `BACKEND_FEDERATED_QUERY_USE_CASES` |      ❌     | Used to activate federated queries for selected use cases. Format: CSV string , e.g: "MTB,RD" |
| `COMPOSE_FILE`            |      ❌     | Set to `docker-compose.yml:docker-compose.authup-certificates.yml` to let Authup check client certificates (see [below](#client-certificates-checked-by-authup)) |


-------
### Proxy Setup

As shown in the system overview diagram above, the backend and frontend components are operated behind a reverse proxy.
In a production setting, this would handle TLS termination (including mutual TLS for API endpoints not secured by a login mechanism).
Also, unless your site were to use the Samply infrastructure with plain HTTP connection between Samply Proxy and DNPM:DIP backend, a forward proxy
is required to handle TLS to the broker server, and in case of the NGINX broker also the client certificate for mutual TLS (see below about the Backend Connector).

The default set-up uses NGINX as (reverse) proxy server.

Template configuration files for the respective proxy servers are in `nginx/sites-available`. 
The `init.sh` script creates non-template local copies of these in `nginx/sites-enabled`:

| File                                        | Meaning                                                           | 
|---------------------------------------------|-------------------------------------------------------------------|
| `nginx/sites-enabled/reverse-proxy.conf`     | Reverse Proxy using plain HTTP                                    |
| `nginx/sites-enabled/tls-reverse-proxy.conf` | Reverse Proxy using HTTPS (using provided dummy certificate)      |
| `nginx/sites-enabled/forward-proxy.conf`     | Forward Proxy for outgoing requests to DNPM:DIP peers             |

> **NOTE for NGINX experts**
>
> Although the usual procedure is to keep configs in `sites-available` and activate them using symbolic links in `sites-enabled`, we couldn't yet get this to work with the bound local directory.
> Hence the copying of actual config files in `sites-enabled`.
> This might be eventually corrected.

Aside from this, `./certs` contains the provided default certificates:

| File                      | Meaning                                                           | 
|---------------------------|-------------------------------------------------------------------|
| `./certs/dnpm-server-cert.pem` | Server certificate                                           |
| `./certs/dnpm-server-key.pem`  | Server certificate's private key                             |
| `./certs/dnpm-client-cert.pem` | Client certificate for use in mutual TLS with external peers |
| `./certs/dnpm-client-key.pem`  | Client certificate's private key                             |

This is bound to directory `/etc/ssl/certs` of the `nginx` container, to which certificates file paths in the configurations are pointing.

From this default set-up, you can make local customizations by adapting the respecitve files or removing them from `site-enabled`, as shown in the following examples.


> **NOTE for existing sites**: `init.sh` keeps the proxy files you already have, so a change of a template does not reach them. Add the following line next to the other `proxy_set_header` lines of the server in `nginx/sites-enabled/reverse-proxy.conf` and `nginx/sites-enabled/tls-reverse-proxy.conf`, then restart NGINX:
>
> ```nginx
> proxy_set_header X-Forwarded-Tls-Client-Cert "";
> ```
>
> It keeps a caller from handing a client certificate to Authup through a header. Authup reads that header only when it is told to (`CERTIFICATE_SOURCE=forwarded`), which is off by default.

#### HTTPS only

In a production setup, you will probably want to have the reverse proxy using only HTTPS, so remove the plain HTTP proxy configuration `.../sites-enabled/reverse-proxy.conf`.

> **NOTE**: `init.sh` only creates files that are missing, so it keeps what you adapted. A file you removed, like this one, is created again by the next run: remove it again afterwards.


#### Real Server and Client certificates

In production, you must provide you real server certificate and key, and in case your site uses the "NGINX Broker" for cross-site communication, also the client certificate and key for mutual TLS.
Provide these by either _overwriting_ the respective files in `./certs`, or simply adding these to `./certs` and _adapting_ the file paths in `tls-reverse-proxy.conf` and `forward-proxy.conf`.

> **NOTE**: Please do not overwrite the following certificate files:
>
>| File                      | Meaning                                                           | 
>|---------------------------|-------------------------------------------------------------------|
>| `./certs/ca-chain.pem`     | Certificate chain of the central broker's server certificate (for remote host verification)                     |
>| `./certs/dnpm-ca-cert.pem` | Certificate of the DNPM CA from which the client certificates originate (for client verification in mutual TLS) |


#### :bangbang: Securing Backend APIs

Some of the backend's API endpoints meant to be accessed by "system agents" instead of users via their browser are not protected by a login-based mechanism, and MUST be secured by other means.

| API | URI pattern | Purpose |
|--------|---------------|----------|
| Peer-to-Peer API | `/api/{usecase}/peer2peer/...` | Calls among DNPM:DIP nodes (status check, federated queries) | 
| [ETL API](https://github.com/dnpm-dip/api-gateway/blob/main/app/controllers/README.md#example-data-and-etl-api) | `/api/{usecase}/etl/...` | Integration with local ETL setup (data upload, deletion) |
| Controlling API | `/api/{usecase}/controlling/...` | Reporting on the data of your site for controlling purposes |

The following sections describe available options for the respective sub-API.

> :warning: **NOTE**: In the default setup only the Peer-to-Peer API is protected (by mutual TLS). The ETL API and the Controlling API are served to every caller that reaches the reverse proxy, at every site, until you secure them by one of the options below.
> The Controlling API is secured in the same ways as the ETL API.

Instead of the options per sub-API, all three can be handed to Authup: see [Client certificates checked by Authup](#client-certificates-checked-by-authup).


##### Peer-to-Peer API
---------

The setup varies depending on whether your site is connected to the "NGINX Broker" with inbound HTTPS or outbound-only HTTPS with the MIRACUM Polling Module (see [below](https://github.com/dnpm-dip/deployment?tab=readme-ov-file#polling-setup)), or whether you are connected to the Samply Broker.

**Case: NGINX Broker with inbound HTTPS**

The default security mechanism here is mutual TLS, as is already pre-configured.

In a production setting, however, you might use _different_ reverse proxy servers (with differents FQDNs) to expose the backend to internal clients (browser, ETL setup) separately from this "peer to peer API" destined for external calls (DNPM broker).
In this case, you could split the reverse proxy configuration accordingly, and perform the following adaptations:

- Remove the optional mutual TLS verification and `location ~ /api(/.*)?/peer2peer { ... }` from the _internal_ reverse proxy
- Make mutual TLS verification _mandatory_ in the external reverse proxy and only allow requests to the peer-to-peer API:
```nginx

  ...
  ssl_verify_client        on;
  ssl_verify_depth         1;

  location ~ /api(/.*)?/peer2peer {
    proxy_pass http://backend:9000;
  }

  # No other location entries!
```

**Case: NGINX Broker with Polling Module (outbound-only HTTPS)**

In this case, given that the "peer-to-peer API" is not directly exposed to incoming requests from the broker, but reached indirectly via the Polling Module, the mutual TLS check might be discarded altogether. 

**Case: Samply Beam Connect**

This case is similar to the above one: the "peer-to-peer API" is not directly exposed to incoming requests from the broker, but reached indirectly via Samply Beam Connect, so the mutual TLS check might be discarded altogether. 


##### ETL API
---------

Here are multiple possibilities to secure this sub-API.

**Mutual TLS**

As shown in the above system overview diagram, access to the ETL API could be secured by [mutual TLS](https://docs.nginx.com/nginx/admin-guide/security-controls/securing-http-traffic-upstream/).
For this, you would add a correponding check:
```nginx

  ...
  ssl_client_certificate   /etc/ssl/certs/my-ca-cert.pem;  # Path to trusted CA delivering the client cert used by the ETL stup
  ssl_verify_client        on;
  ssl_verify_depth         1;


  # Enforce mutual TLS for calls to ETL API endpoints
  location ~ /api(/.*)?/etl {
    if ($ssl_client_verify != "SUCCESS") {
       return 403;
    }
    proxy_pass http://backend:9000;
  }

```
However, whereas the validity of client certificates for mutual TLS on the peer-to-peer API (see above) is checked against the DNPM CA, you would use an internal CA here, or alternatively, white-list only the certificate used by the ETL setup:
```nginx
  ...
  ssl_client_certificate   /etc/ssl/certs/client-cert.pem;  # Client certificate(s) white-list 
  ssl_verify_client        on;
  ssl_verify_depth         0;
```

**HTTP Basic Authentication**

Alternatively, access to the ETL API can be secured using HTTP Basic Authentication, as described in [the NGINX docs](https://docs.nginx.com/nginx/admin-guide/security-controls/configuring-http-basic-authentication/). 


#### Client certificates checked by Authup

Optionally, Authup decides which client certificate may call the Peer-to-Peer, ETL and Controlling API. NGINX still performs the TLS handshake (the proof that the caller holds the private key) and then asks Authup on every call.

What you get:

- Every caller is a _client_ in Authup, recognised by the CA and the subject of its certificate: the DNPM broker, your ETL setup, a controlling tool.
- Each client only reaches the API it holds the permission for (`dnpm_peer2peer`, `dnpm_etl`, `dnpm_controlling`). The ETL and Controlling API are no longer open.
- One caller is cut off by deactivating its client, effective with the next call. Nothing changes for the others.
- Nothing changes for the callers themselves, the portal or the backend. Certificates you already have stay in use.

It is off by default, and switched on by one line in `.env`. It requires Authup `1.0.0-beta.81` or newer, which the default image tag (`latest`) provides: only check this if you set `AUTHUP_IMAGE_TAG`.

##### Files

| File | Yours to adapt | Meaning |
|------|:--------------:|---------|
| `docker-compose.authup-certificates.yml` | ❌ | The switch: turns on Authup's check and exchanges the reverse proxy files |
| `authup/provisioning/dnpm.yaml` | ❌ | The three permissions and the DNPM CA. A new DNPM CA arrives here with `git pull` |
| `authup/provisioning/site.yaml` | ✔️ | Your callers: the clients, their certificates, and CAs of your site. Created by `init.sh` |
| `nginx/sites-enabled-authup/tls-reverse-proxy.conf` | ✔️ | Reverse proxy using HTTPS. Created by `init.sh` |
| `nginx/sites-enabled-authup/internal.conf` | ✔️ | Listener inside the docker network for the polling module / Samply Beam Connect, and the redirect from HTTP to HTTPS. Created by `init.sh` |
| `nginx/nginx.authup.conf` | ❌ | Replaces `nginx.conf`: loads `nginx/sites-enabled-authup/` and the forward proxy |
| `nginx/snippets/*.conf` | ❌ | The list of API routes and the question to Authup |
| `certs/client-ca-hints.pem` | ✔️ | The CAs NGINX names to callers when it asks for a certificate. Created by `init.sh` |
| `polling-config/config.authup.properties` | ❌ | Polling module configuration pointing to the internal listener |

`nginx/sites-enabled/forward-proxy.conf` stays in use as it is. The two reverse proxy files in `nginx/sites-enabled/` are not used while the switch is on, and are neither changed nor removed.

##### Switching on

1. Pull this repository and run `./init.sh`. It only adds the files that are missing.
2. Fill in `authup/provisioning/site.yaml` **before the first start**: one client per caller, each with the subject of its certificate and the CA that issued it. The file contains commented examples.
    - The DNPM CA is already there as `dnpm-ca` (from `dnpm.yaml`, which you do not edit). A CA of your site, e.g. the one of your ETL setup's certificate, is added under `trustAnchors`. For an intermediate CA, add the intermediate itself.
    - The subject must be spelled the way Authup reads it from the certificate. Print it with:
      ```bash
      openssl x509 -in client.crt -noout -subject \
        -nameopt esc_2253,esc_ctrl,utf8,sep_comma_plus_space,oid | sed 's/^subject= *//'
      ```
    - The client of the DNPM broker (`dnpm-broker`) is commented out, because the subject of the broker's certificate is not published here yet. Until you have added it, **calls from other sites through the broker are refused**.
3. Carry over to `nginx/sites-enabled-authup/tls-reverse-proxy.conf` what you adapted in `nginx/sites-enabled/tls-reverse-proxy.conf`, i.e. usually the paths of your server certificate and key. Do not add `proxy_set_header` lines inside a `location` there: such a location loses the headers set for the whole server, including the one that removes a certificate header sent by the caller.
4. Append the certificate of every CA of your site to `certs/client-ca-hints.pem`. For an intermediate CA append its root as well, otherwise NGINX answers its certificates with `400`. The file grants nothing: it only tells callers (and browsers) which certificates are worth offering.
5. Add this line to `.env`:
   ```
   COMPOSE_FILE=docker-compose.yml:docker-compose.authup-certificates.yml
   ```
6. Run `docker compose up -d`.

What callers get afterwards:

| Status | Meaning |
|--------|---------|
| `401` | No certificate, or one that belongs to no active client |
| `403` | The client lacks the permission for this API |
| `400` | The certificate is expired (answered by NGINX itself) |
| `500` | Authup could not be asked. Nothing is served unchecked |
| `404` | The route is not in the list of API routes (`nginx/snippets/api-routes.conf`). A new route of the backend arrives there with `git pull` |

Authup's log (`docker compose logs authup`) names the reason and the presented subject of every refused call.

##### Changing callers later

Clients in `site.yaml` are only _created_ from the file. Once a client exists, a restart changes neither the client nor its certificates, so that what you switch off stays off. Later changes are therefore made in Authup's admin console (`{BASE_URL}/auth/console/admin`):

- **Cut a caller off:** open the client and deactivate it. Its next call is answered with `401`. Activate it again to let it back in.
- **A caller got a certificate with another subject, or from another CA:** on the _Security_ tab of the client, add a certificate identity (CA, type `subject`, the new subject, or paste the certificate) and delete the old one when it is no longer used.
- **The DNPM CA is replaced:** the new CA arrives with `git pull` as a second trust anchor (e.g. `dnpm-ca-2`) and is loaded with the next restart of Authup. Then add a certificate identity with the new anchor to the `dnpm-broker` client in the console, as above: the existing client does not get it from the file.
- **A further caller:** add it to `site.yaml` and restart Authup, or create it in the console (authentication method _TLS certificate_, a certificate identity, and one of the three permissions).

##### Going back

Remove the `COMPOSE_FILE` line from `.env` and run `docker compose up -d`. The reverse proxy files in `nginx/sites-enabled/` are in use again, unchanged. The clients stay in Authup and have no effect.

##### Limits

- **Peer sites cannot be told apart.** Every other site reaches yours through the DNPM broker, with the broker's certificate. `dnpm-broker` is therefore one client for all of them, and deactivating it cuts off all peer traffic.
- **Polling module and Samply Beam Connect** do not present a certificate. They reach the Peer-to-Peer API (and nothing else) through a listener on port `8080` of the `nginx` container, which is not published. The polling module of this setup is pointed there automatically. If Samply Beam Connect runs outside this docker compose setup, publish the port on a loopback or otherwise restricted address only, never publicly.
- **Plain HTTP serves nothing** while the switch is on: port 80 redirects to HTTPS.
- **Separate internal and external reverse proxies:** if you split the reverse proxy (see above), use the same snippet in each of them (`include /etc/nginx/snippets/api-routes.conf;`), together with the `ssl_client_certificate`, `ssl_verify_client optional_no_ca` and `proxy_set_header` lines of the template.
- **Another proxy in front of NGINX:** the TLS handshake with the caller must end at this NGINX, since only there the certificate is proven. Adapt `X-Forwarded-For` in `tls-reverse-proxy.conf` if such a proxy passes the connection through.


#### Forward Proxy

As mentioned above, TLS connections from the DNPM:DIP backend to the broker are handled by a forward proxy configured via `nginx/sites-enabled/forward-proxy.conf`. 

Adapt the hostname of the broker server in this file, especially in case your site uses the Samply Infrastructure, in order to point to your local Samply Beam Connect server.

> :warning: **NOTE**:
> In the template config file, the default activated `location` block uses _dynamic_ resolution of the defined upstream server.
> This is due to the fact that in the simpler case that's below, where a `proxy_pass` directive is used, the NGINX tries to check whether the configured upstream
> is reachable _upon start-up_ and when this fails, the NGINX service fails to start altogether. This issue is avoided with the default configuration using dynamic resolution,
> but at the disadvantage that this setup might also lead to errors of the form "no resolver defined to resolve ...", which requires configuring a `resolver` (see the template).
>
> Ideally, once the connection between the DNPM:DIP node setup and broker server (i.e. either thr "NGINX Broker" or Samply Beam Proxy) is possible, you should activate
> the second `location` block commented by default.

##### Making NGINX forward proxy pass through a corporate proxy

In case your site has a "corporate proxy" to forward requests out of the local/clinical network to the central NGINX broker, some more elaborate tweaks are required
because NGINX cannot be configured to use a proxy when acting as proxy client.

For this situation, one possible solution is to use `socat` along the following lines to set up TCP forwarding to `dnpm.medizin.uni-tuebingen.de` via the local VM port `8553`:

* Install `socat`
* Example `socat` configuration:
Adapt `PROXY_IP` and `PROXY_PORT`, and in case proxy authentication is required `USER`:`PASSWD`
```
socat TCP4-LISTEN:8553,reuseaddr,fork PROXY:{PROXY_IP}:dnpm.medizin.uni-tuebingen.de:443,proxyport={PROXY_PORT},proxyauth={USER}:{PASSWD}
```
This had best be set up as a service unit, in order to avoid having to execute the command every time.

* In `docker-compose.yml` add `extra_hosts` to service `nginx`:

**Variant 1**: via `host.docker.internal` 
```yaml
nginx:
  ...
  extra_hosts:
    - "host.docker.internal:host-gateway"
```

**Variant 2**: Alternatively, this explicit setting might work, depending on your local setup
```yaml
nginx:
  ...
  extra_hosts:
    - "dnpm.medizin.uni-tuebingen.de:127.0.0.1"
```

* In `./nginx/sites-enabled/forward-proxy.conf` adapt `proxy_pass` directives:

In case of the first `extra_hosts` setting above (via `host.docker.internal:8553`):
```nginx
# Server name override required, because the upstream certificate doesn't match 'host.docker.internal'.
proxy_ssl_name dnpm.medizin.uni-tuebingen.de;
...
proxy_pass https://host.docker.internal:8553;
```
But in case of the second explicit setting, the `proxy_ssl_name` directive can be skipped:
```nginx
proxy_pass https://dnpm.medizin.uni-tuebingen.de:8553;
```

-------
### Polling Setup 

The DIP backend is a server component. For situations in which inbound HTTPS to it is not admissible, a polling-based layer of indirection is required. 
One option in conjunction with the central NGINX broker is the [HttpPollingModule](https://github.com/stefan-m-lenz/HttpPollingModule), which has been included in the [default deployment](https://github.com/dnpm-dip/deployment/blob/9831c676b40c41d55fda7219f2dbe2ef213d56e6/docker-compose.yml#L100-L111) setup.

Here are the necessary steps in order to activate the polling module:

* In the local [NGINX forward proxy](https://github.com/dnpm-dip/deployment?tab=readme-ov-file#forward-proxy) configuration file `./nginx/sites-enabled/forward-proxy.conf` (created from the template file in `./nginx/sites-available/`),
 uncomment the `location` block acting as [queue proxy](https://github.com/dnpm-dip/deployment/blob/9831c676b40c41d55fda7219f2dbe2ef213d56e6/nginx/sites-available/forward-proxy.template.conf#L21-L25) and also set the virtual host name of your site's queue server in the central NGINX broker.
* When starting the docker compose setup, activate the `polling` [profile](https://docs.docker.com/compose/how-tos/profiles/): `docker compose --profile polling up`

Alternatively, your site can use the Samply Infrastructure.


-------
### Backend

The following components/functions of the backend are configured via external configuration files.
These files are expected by the application in the directory `./backend-config` bound to docker volume `/dnpm_config` in `docker-compose.yml`.


-------
#### Play HTTP Server

The Play HTTP Server in which the backend application runs is configured via file `./backend-config/production.conf`.
The template provides defaults for all required settings.

##### Allowed Hosts

Given that the backend service is operated behind the reverse proxy and not exposed directly, the [Allowed hosts filter](https://www.playframework.com/documentation/3.0.x/AllowedHostsFilter) is disabled by default.
In case you were to deviate from this setup and directly expose the backend service, you should consider re-activateing this filter and configure the necessary allowed hosts accordingly:

```bash
...
hosts {
  allowed = ["your.host.name",...]
}
```
##### Payload size

Depending on the expected size of data uploads, the memory buffer can also be adjusted, e.g.:

```bash
...
http.parser.maxMemoryBuffer=10MB
```

-------
#### Persistence

Persistence by the backend uses docker volume `backend-data`. 

-------
#### Logging

Logging is based on [SLF4J](https://slf4j.org/).
The SLF4J implementation plugged in by the Play Framework is [Logback](https://logback.qos.ch/), which is configured via file `./backend-config/logback.xml`.
The default settings in the template define a daily rotating log file `dnpm-dip-backend[-{yyyy-MM-dd}].log` stored in sub-folder `/logs` of the docker volume bound for persistence (see above).

You might consider removing/deactivating the logging [appender to STDOUT](https://github.com/dnpm-dip/deployment/blob/master/backend-config/logback.template.xml#L30)


-------
#### Application Config

The Backend application itself is configured via `./backend-config/config.xml`.
The main configuration item there depends on the type Connector used for communication with external DNPM:DIP node peers.

##### Case: `broker` Connector (Default)

The connector for the hub/spoke network topology used in DNPM, based on a central broker accessed via a local Broker Proxy (see system overview diagram).
The connector performs "peer discovery" by fetching the list of external peers from the central broker.

If desired, you can override the request time-out (seconds), and in case you prefer the connector to periodically update its "peer list", instead of just once upon start-up, set the period (minutes).


##### Case: `peer2peer` Connector

The connector based on a peer-to-peer network topology, i.e. with direct connections among DNPM:DIP nodes. (Provided only for potential backward compatibility with the "bwHealthCloud" infrastructure).

In this case, each external peer's Site ID, Name, and BaseURL must be configured in a dedicated element, as shown in the [template](https://github.com/dnpm-dip/deployment/blob/master/backend-config/config.template.xml#L15).


#### HGNC Gene Set Provision

DNPM:DIP uses many different code/terminology systems. Whereas most of these, e.g. ICD-10-GM, ICD-O-3, ATC, etc come pre-packaged with the backend component,
the HGNC gene set must be actively provided, as it changes more rapidly than most other code systems with a yearly versioning scheme.
DNPM:DIP thus has various strategies to obtain a regularly updated version of the HGNC Gene Set (JSON).

##### Download 
By default, the application attempts to download the HGNC gene set from where it is provided by HUGO (see [https://genenames.org/download/](https://genenames.org/download/) - Complete set new JSON).

Given that this host might not be available from within your secluded clinical network, an alternative URL can be defined via environment variable `BACKEND_HGNC_GENESET_URL` in [`.env`](https://github.com/dnpm-dip/deployment?tab=readme-ov-file#docker-compose-environment).
This could point to some local proxy for the HGNC gene set: `BACKEND_HGNC_GENESET_URL=http://HOSTNAME/hgnc_complete_set.json`

###### NGINX Broker as HGNC Proxy 
A regularly updated version of the HGNC gene set is provided via the central NGINX server acting as Broker for DNPM. If your site is connected to this NGINX Broker, you can thus simply configure the backend to fetch it from there via the DNPM:DIP setup's local NGINX _forward_ proxy by setting `BACKEND_HGNC_GENESET_URL=http://nginx:9010/hgnc_complete_set.json`.

##### File provision
Alternatively, DNPM:DIP looks for the HGNC complete set JSON file under `.../hgnc/hgnc_complete_set.json` in the docker volume [`backend-data`](https://github.com/dnpm-dip/deployment/blob/c7e593622c5dc0e7fb8b98e0093add4c658f5246/docker-compose.yml#L5) used for persistence (see above).
Instead of enabling direct download by DNPM:DIP, you can thus also provide it yourself by setting up a regular download and update of this file (e.g. as a `cronjob`) in the folder corresponding to this docker volume. Here as a bash script sample:

```bash
#!/bin/bash

# Download hgnc_complete_set.json, e.g.
curl -X GET https://storage.googleapis.com/public-download-files/hgnc/json/json/hgnc_complete_set.json > hgnc_complete_set.json

# Move it to the location where expected by DNPM:DIP
mv hgnc_complete_set.json /var/lib/docker/volumes/..._backend-data/_data/hgnc/hgnc_complete_set.json
```

##### Fallback
In case of failure to obtain an up-to-date HGNC gene set, the application falls back to a pre-packaged, but thus possibly older version of it.


## Further Links

* DNPM:DIP Backend: [REST API Docs](https://github.com/dnpm-dip/api-gateway/blob/main/app/controllers/README.md)

