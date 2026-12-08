# Dynamic Application Security Testing (DAST) Scripts

Wrapper scripts that run open source DAST scanners in Docker.

All scripts require a target URL (`-t/--target http(s)://example.com`). You can pass arguments directly into the wrapped tools with `-- --other-option`.

> [!IMPORTANT]
> Only scan systems you own or have written permission to test. Using any of these tools without explicit permission and authorization is likely illegal.

## Tools

- [Nikto](#nikto)
- [Nuclei](#nuclei)
- [Wapiti](#wapiti)
- [ZAP](#zap)

## Nikto

[Nikto](https://github.com/sullo/nikto) is a web server scanner. It checks for outdated server software, dangerous default files and misconfigurations. It is quick, but it doesn't test application logic or injection flaws. The script clones the repo and builds the image the first time it runs.

### Examples

```shell
./nikto-scan.sh -t https://staging.example.com
```

```shell
./nikto-scan.sh -t https://staging.example.com -- -Tuning 123 -ssl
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

## Wapiti

[Wapiti](https://github.com/wapiti-scanner/wapiti) is a black-box web vulnerability scanner. It crawls the app and fuzzes parameters, looking for SQL injection, XSS, command injection, XXE, SSRF and similar flaws. The script clones the repo and builds the image the first time it runs.

### Examples

```shell
./wapiti-scan.sh -t https://staging.example.com \
  -H "Authorization: Bearer $TOKEN" -- --scope folder --module sql,xss
```

```shell
./wapiti-scan.sh -t https://staging.example.com -- \
  --form-url https://staging.example.com \
  --form-data "username=admin&password=secret"
```

## sqlmap

[sqlmap](https://github.com/sqlmapproject/sqlmap) is a dedicated SQL injection tool. It detects injection flaws in parameters and forms, and it can also exploit them. By default the script crawls the site to depth 3, tests the forms it finds, and runs without prompts. It sends real injection payloads, so use staging only. The repo has no Dockerfile, so the script writes a small one and builds the image the first time it runs.

### Examples

```shell
./sqlmap-scan.sh -t ttps://staging.example.com
```

```shell
./sqlmap-scan.sh -t ttps://staging.example.com \
  -H "Authorization: Bearer $TOKEN" -- --level 2 --risk 1
```

## ZAP

[ZAP](https://www.zaproxy.org/) is a free, open source web app scanner. There are two scripts: `zap-baseline-scan.sh` runs a passive scan that sends no attack payloads, and `zap-full-scan.sh` runs a full active scan that can take hours. Use the full scan on staging only.

### Examples

```shell
./zap-baseline-scan.sh -t https://staging.example.com
```

```shell
./zap-full-scan.sh -t https://staging.example.com -- -m 10 -j
```
