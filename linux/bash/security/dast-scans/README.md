# Dynamic Application Security Testing (DAST) Scripts

Wrapper scripts that run open source DAST scanners in Docker.

All scripts require a target URL (`-t/--target http(s)://example.com`). You can pass arguments directly into the wrapped tools with `-- --other-option`.

> [!IMPORTANT]
> Only scan systems you own or have written permission to test. Using any of these tools without explicit permission and authorization is likely illegal.

## WAF Bypass Header

If your site sits behind a WAF (such as Cloudflare) that blocks scanners, set `SCAN_BYPASS_TOKEN` and every script sends it as an `X-Scan-Bypass` header on each request. Your WAF needs a matching skip rule for that header and value.

```shell
export SCAN_BYPASS_TOKEN='<your token>'
./nuclei-scan.sh -t https://staging.example.com
```

The token comes from the environment, so it stays out of the script and your shell history. Scope the WAF rule to your staging hostname, skip as few protections as you can, and rotate the token when you finish. Tools that support `-H` can also take extra headers on the command line, for example `-H "Authorization: Bearer $TOKEN"`.

### Test the Bypass Header

You can run the [`start_local_listener.py` script](./start_local_listener.py) to spawn a local webserver that simply prints the incoming requests and their headers. Use this to validate the `X-Scan-Bypass` token is being passed successfully.

In one terminal, run `python ./start_local_listener.py`, then in another terminal run one of the scans with `-t http://<your-ip-address>:8000`.

## Tools

- [Nikto](#nikto)
- [Nuclei](#nuclei)
- [Wapiti](#wapiti)
- [sqlmap](#sqlmap)
- [ZAP](#zap)

## Nikto

[Nikto](https://github.com/sullo/nikto) is a web server scanner. It checks for outdated server software, dangerous default files and misconfigurations. It is quick, but it doesn't test application logic or injection flaws. The script clones the repo and builds the image the first time it runs. It doesn't support `-H`, so use `SCAN_BYPASS_TOKEN` for the bypass header.

Nikto is a pretty aggressive scanner, you are more likely to run into blocks with it than the other scanners. You can pass values like `-- -Plugins tests` to limit which tests run, and `-- -Pause 1` to add pauses between requests (which will also make the scan take significantly longer).

A good scan to run is:

```shell
./nuclei-scan.sh -t "${TARGET}" --severity info,low,medium,high,critical -- -rl 10 -c 5 -bs 1 -ni -duc -sresp -srd /out/responses -rd X-Scan-Bypass
```

It runs a scan at a low speed and saves every request/response for review.

### Examples

```shell
./nikto-scan.sh -t https://staging.example.com
```

```shell
./nikto-scan.sh -t https://staging.example.com -- -Tuning 123 -ssl
```

```shell
## WAF bypass header
SCAN_BYPASS_TOKEN="$TOKEN" ./nikto-scan.sh -t https://staging.example.com
```

## Nuclei

[Nuclei](https://github.com/projectdiscovery/nuclei) is a template-based scanner. It uses community templates to find known CVEs, misconfigurations, exposed panels and default credentials. It is fast, but it doesn't crawl, so it only tests the URL you give it.

Nuclei is an aggressive scanner. Its defaults send up to 150 requests per second, so tune it before pointing it at a production or Cloudflare-protected site.

### Wrapper options

| Option              | What it does                                                                              | Default                    |
| ------------------- | ----------------------------------------------------------------------------------------- | -------------------------- |
| `-t`, `--target`    | Target URL (the wrapper's flag, not Nuclei's template flag)                               | required                   |
| `-f`, `--format`    | Report format: `jsonl`, `json` or `sarif`                                                 | `jsonl`                    |
| `--severity <list>` | Comma-separated severities to run: `info`, `low`, `medium`, `high`, `critical`, `unknown` | `low,medium,high,critical` |
| `-H`, `--header`    | Header added to every request (repeatable)                                                | none                       |
| `--rebuild`         | Re-clone, rebuild the image, refresh templates                                            | off                        |

Use `--severity`, not `-- -severity`, to filter by severity. Everything after `--` goes straight to Nuclei, so inside that section `-t` means templates and `-s` means severity.

### Speed and rate limits

Pass these after `--`, for example `-- -rl 5`.

| Flag                | What it does                                                                    | Default |
| ------------------- | ------------------------------------------------------------------------------- | ------- |
| `-rl`               | Maximum requests per second                                                     | 150     |
| `-rld`              | Window for the `-rl` limit                                                      | 1s      |
| `-c`                | Templates running in parallel                                                   | 25      |
| `-bs`               | Hosts analyzed in parallel per template                                         | 25      |
| `-pc`               | Payload concurrency per template                                                | 25      |
| `-timeout`          | Seconds to wait for a response                                                  | 10      |
| `-retries`          | Retries on a failed request                                                     | 1       |
| `-mhe`              | Errors before a host is skipped                                                 | 30      |
| `-nmhe`             | Never skip a host because of errors                                             | off     |
| `-host-backoff`     | Slow down a host that starts blocking (429, repeated 403s, connection failures) | off     |
| `-host-backoff-max` | Longest delay applied to a blocking host                                        | 30s     |

`-rl` caps the total request rate whatever `-c` and `-bs` are set to. `-rlm` (requests per minute) is deprecated. `-host-backoff` and `-host-backoff-max` are in the current source build the script uses, but not in older releases.

```shell
## Gentle: ~5 requests/second, one host at a time
./nuclei-scan.sh -t "${TARGET}" -- -rl 5 -c 5 -bs 1

## Gentle, and slow down automatically if Cloudflare starts blocking
./nuclei-scan.sh -t "${TARGET}" -- -rl 5 -c 5 -bs 1 -host-backoff

## Very slow: about 1 request every 2 seconds
./nuclei-scan.sh -t "${TARGET}" -- -rl 1 -rld 2s -c 2 -bs 1

## Fail fast on a flaky site
./nuclei-scan.sh -t "${TARGET}" -- -timeout 5 -retries 0
```

### Choosing templates

| Flag                        | What it does                                                                                                                |
| --------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `-tags a,b`                 | Run only templates with these tags, such as `cve`, `exposure`, `misconfig`, `tech`                                          |
| `-etags`, `-exclude-tags`   | Skip templates with these tags, such as `-etags dos,intrusive`                                                              |
| `-es`, `-exclude-severity`  | Skip these severities                                                                                                       |
| `-t`, `-templates`          | Run a template file or directory, such as `-t http/exposures/`                                                              |
| `-id`, `-template-id`       | Run specific template IDs, wildcards allowed                                                                                |
| `-eid`, `-exclude-id`       | Skip specific template IDs                                                                                                  |
| `-et`, `-exclude-templates` | Skip a template file or directory                                                                                           |
| `-pt`, `-type`              | Filter by protocol: `dns`, `file`, `http`, `headless`, `tcp`, `workflow`, `ssl`, `websocket`, `whois`, `code`, `javascript` |
| `-a`, `-author`             | Filter by template author                                                                                                   |
| `-tc`                       | Filter with an expression, such as `contains(tags,'cve') && contains(tags,'ssrf')`                                          |
| `-as`, `-automatic-scan`    | Detect the site's technology first, then pick matching templates                                                            |
| `-nt`, `-new-templates`     | Run only templates added in the latest release                                                                              |
| `-tl`                       | List the templates a filter would run, without scanning. Use it to preview                                                  |
| `-tgl`                      | List all available tags                                                                                                     |

Filters combine with AND. For example, `-tags cve --severity high,critical` runs only templates that have the `cve` tag and are high or critical.

```shell
## High and critical findings only
./nuclei-scan.sh -t "${TARGET}" --severity high,critical

## Include informational findings
./nuclei-scan.sh -t "${TARGET}" --severity info,low,medium,high,critical

## Only exposure and misconfiguration templates, skipping risky ones
./nuclei-scan.sh -t "${TARGET}" -- -tags exposure,misconfig -etags dos,intrusive

## Preview what a filter would run before scanning
./nuclei-scan.sh -t "${TARGET}" --severity high,critical -- -tags cve -tl

## One template directory, HTTP only
./nuclei-scan.sh -t "${TARGET}" -- -t http/exposures/ -pt http

## Specific template IDs (wildcards allowed)
./nuclei-scan.sh -t "${TARGET}" -- -id 'CVE-2021-*'

## Let Nuclei detect the technology and choose templates
./nuclei-scan.sh -t "${TARGET}" -- -as

## Only templates added in the latest release
./nuclei-scan.sh -t "${TARGET}" -- -nt

## Expression filter
./nuclei-scan.sh -t "${TARGET}" -- -tc "contains(tags,'cve') && contains(tags,'ssrf')"
```

### Other options

| Flag                                      | What it does                                                                                                                   |
| ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `-ni`, `-no-interactsh`                   | Disable the out-of-band server and skip templates that need it. Without it, Nuclei contacts public servers such as `oast.site` |
| `-duc`, `-disable-update-check`           | Don't check for engine or template updates at startup                                                                          |
| `-dr`, `-disable-redirects`               | Don't follow redirects. `-fhr` follows only same-host redirects                                                                |
| `-dc`, `-disable-clustering`              | Run each template's requests separately instead of grouping them                                                               |
| `-spm`, `-stop-at-first-match`            | Stop after the first match. This can break template logic                                                                      |
| `-sresp`, `-store-resp` with `-srd <dir>` | Save every request and response for review                                                                                     |
| `-rd <key>`                               | Redact a header or key from saved output                                                                                       |
| `-elog <file>`                            | Log errors to a file, useful for seeing Cloudflare blocks                                                                      |
| `-stats`                                  | Print progress statistics                                                                                                      |

```shell
## No outbound traffic to public OAST servers, no update check
./nuclei-scan.sh -t "${TARGET}" -- -ni -duc

## Log errors and show progress; files land in scan-results/nuclei/
./nuclei-scan.sh -t "${TARGET}" -- -elog /out/errors.log -stats

## Save requests and responses for review, redacting the bypass header
SCAN_BYPASS_TOKEN="$TOKEN" ./nuclei-scan.sh -t "${TARGET}" \
  -- -sresp -srd /out/responses -rd X-Scan-Bypass

## Don't follow redirects
./nuclei-scan.sh -t "${TARGET}" -- -dr
```

Saved responses and `-debug` output contain request headers. Nuclei redacts credential headers such as `Authorization` and `Cookie` by default, but not custom headers like `X-Scan-Bypass`. Add `-rd X-Scan-Bypass` whenever you save or share them.

### Examples

```shell
## Default scan
./nuclei-scan.sh -t https://staging.example.com

## SARIF report for CI
./nuclei-scan.sh -t https://staging.example.com -f sarif

## Authenticated, moderate speed, selected tags
./nuclei-scan.sh -t https://staging.example.com \
  -H "Authorization: Bearer $TOKEN" -- -rl 25 -c 10 -tags exposure,misconfig

## WAF bypass header; -rd redacts the header from saved results
SCAN_BYPASS_TOKEN="$TOKEN" ./nuclei-scan.sh -t https://staging.example.com -- -rd X-Scan-Bypass

## Cloudflare-protected site: slow, quiet, only serious findings
SCAN_BYPASS_TOKEN="$TOKEN" ./nuclei-scan.sh -t [https://www.example.com](https://www.example.com) \
  --severity medium,high,critical \
  -- -rl 5 -c 5 -bs 1 -host-backoff -ni -duc -rd X-Scan-Bypass
```

## Wapiti

[Wapiti](https://github.com/wapiti-scanner/wapiti) is a black-box web vulnerability scanner. It crawls the app and fuzzes parameters, looking for SQL injection, XSS, command injection, XXE, SSRF and similar flaws. The script clones the repo and builds the image the first time it runs.

### Examples

```shell
./wapiti-scan.sh -t https://staging.example.com \
  -H "Authorization: Bearer $TOKEN" -- --scope folder --module sql,xss
```

```shell
./wapiti-scan.sh -t https://staging.example.com -- \
  --form-url [https://staging.example.com/login](https://staging.example.com/login) \
  --form-data "username=admin&password=secret"
```

```shell
## WAF bypass header
SCAN_BYPASS_TOKEN="$TOKEN" ./wapiti-scan.sh -t https://staging.example.com
```

## sqlmap

[sqlmap](https://github.com/sqlmapproject/sqlmap) is a dedicated SQL injection tool. It detects injection flaws in parameters and forms, and it can also exploit them. By default the script crawls the site to depth 3, tests the forms it finds, and runs without prompts. It sends real injection payloads, so use staging only. The repo has no Dockerfile, so the script writes a small one and builds the image the first time it runs.

### Examples

```shell
./sqlmap-scan.sh -t https://staging.example.com
```

```shell
./sqlmap-scan.sh -t https://staging.example.com \
  -H "Authorization: Bearer $TOKEN" -- --level 2 --risk 1
```

```shell
## WAF bypass header
SCAN_BYPASS_TOKEN="$TOKEN" ./sqlmap-scan.sh -t https://staging.example.com
```

## ZAP

[ZAP](https://www.zaproxy.org/) is a free, open source web app scanner. There are two scripts: `zap-baseline-scan.sh` runs a passive scan that sends no attack payloads, and `zap-full-scan.sh` runs a full active scan that can take hours. Use the full scan on staging only. The scripts don't support `-H`, so use `SCAN_BYPASS_TOKEN` for the bypass header.

### Examples

```shell
./zap-baseline-scan.sh -t https://staging.example.com
```

```shell
./zap-full-scan.sh -t https://staging.example.com -- -m 10 -j
```

```shell
## WAF bypass header
SCAN_BYPASS_TOKEN="$TOKEN" ./zap-full-scan.sh -t https://staging.example.com
```
