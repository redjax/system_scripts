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

### Examples

```shell
./nuclei-scan.sh -t https://staging.example.com
```

```shell
./nuclei-scan.sh -t https://staging.example.com \
  -H "Authorization: Bearer $TOKEN" -- -rl 25 -c 10 -tags exposure,misconfig
```

```shell
## WAF bypass header; -rd redacts the header from the saved results
SCAN_BYPASS_TOKEN="$TOKEN" ./nuclei-scan.sh -t https://staging.example.com -- -rd X-Scan-Bypass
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
