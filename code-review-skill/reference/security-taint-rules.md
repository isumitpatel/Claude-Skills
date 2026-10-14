# Security Taint Rules — Java & .NET

Source → Sink → Sanitizer reference for reviewing **Java** and **.NET / C#** code.
Distilled from the FusionLiteInsight SAST rule sets bundled in this skill (see
[Raw rule files](#raw-rule-files)). Use it together with the
[Security Review Guide](security-review-guide.md) (for severity levels and OWASP context),
the [Java Guide](java.md), and the [C# Guide](csharp.md).

## How to use this during review

A vulnerability exists when **tainted data flows from a Source to a dangerous Sink without
a Sanitizer in between.** Review the changed code in three passes:

1. **Find sinks.** Grep the diff for the sink APIs listed below (they are grouped by
   vulnerability class). A sink call alone is a *candidate*, not yet a finding.
2. **Trace the argument back to a source.** Is the data that reaches the sink derived from a
   [Source](#tainted-sources) (HTTP request, file, console, config, DB, deserialized object)?
   If the value is a hard-coded constant or fully server-controlled, it is usually not exploitable.
3. **Check for a sanitizer on the path.** If a [Sanitizer / safe pattern](#sanitizers--safe-patterns)
   neutralizes the taint before the sink (parameterized query, encoder, allow-list, `Path` canonicalization
   + containment check), the finding drops or is downgraded.

Report findings using the severity table in the [Security Review Guide](security-review-guide.md#security-review-severity-levels)
and the skill's severity markers (🔴 `[blocking]` for exploitable injection/RCE, 🟡 `[important]`
for defense-in-depth gaps, 🟢 `[nit]`). Always state the **source → sink path** and the **fix**.

> The categories below (EL, SPEL, EVALUATE, XXE, SQL, SSRF, CRYPTO, HASH, RANDOM, FILE, …) are the
> exact `category` values from the rule files. For an exhaustive, version-specific signature list
> (overloads, parameter indexes), grep the [raw rule files](#raw-rule-files).

---

## 1. Remote Code Execution / Code & Script Injection

Tainted data reaching an interpreter, expression evaluator, or script engine = RCE. **🔴 blocking.**

| Lang | Sink APIs (category) | Notes |
|------|----------------------|-------|
| Java | `groovy.lang.GroovyShell.evaluate/parse/run` (`GroovyOS`, `EVALUATE`) | Groovy = arbitrary JVM code |
| Java | `javax.script.ScriptEngine.eval(...)`, `bsh.Interpreter.eval(...)` (`EVALUATE`) | JSR-223 / BeanShell |
| Java | `org.python.util.PythonInterpreter.exec/eval` (`PY`), `tcl.lang.Interp.eval` (`TCL`) | Jython / Tcl |
| Java | `org.jruby.Ruby.parseEval` (`EVALUATE`) | JRuby |
| Java | Spring `*ScriptEvaluator.evaluate(...)` (`EVALUATE`) | Groovy/BSH/Standard script eval |
| .NET | `System.Reflection.MethodInfo.Invoke`, `Activator`/`Constructor.newInstance` (`OBJECT`/`FX`) | Reflection-driven dispatch from input |

**Review action:** never pass request/file/DB-derived data into these. If dynamic scripting is
required, use a sandbox/allow-list of operations, never raw user input.

## 2. Expression Language & Template Injection (EL / SpEL / SSTI / OGNL)

| Lang | Sink APIs (category) | Vulnerability |
|------|----------------------|---------------|
| Java | `org.apache.commons.jexl.Expression.evaluate`, `jelly...Expression.evaluate` (`EL`) | EL injection |
| Java | `org.springframework.expression...parseExpression / parseTemplate` (`SPEL`) | SpEL injection (RCE) |
| Java | `freemarker.template.Template.process`, `Configuration.getTemplate` (`SSTI`) | Template injection |
| Java | `org.apache.velocity.app.VelocityEngine.evaluate` (`EVALUATE`) | Velocity SSTI |
| Java | `javax.xml.xpath.XPath.evaluate` (`EVALUATE`) | also XPath injection |

**Review action:** template/expression text must be a fixed, developer-controlled string. User
input belongs only in the **data model** passed to the template, never in the template source.

## 3. JNDI / LDAP Lookup Injection (Log4Shell-class)

| Lang | Sink APIs (category) | Vulnerability |
|------|----------------------|---------------|
| Java | `javax.naming.Context/InitialContext/DirContext.lookup`, `getNameParser` (`EVALUATE`) | JNDI injection → RCE |
| Java | `java.rmi.Naming.lookup`, `Registry.lookup` (`EVALUATE`) | RMI lookup |
| Java | Spring `JndiTemplate/JndiLocator*/SimpleJndiBeanFactory.lookup` (`EVALUATE`) | JNDI injection |
| Java | `org.springframework.security.ldap...searchForSingleEntryInternal` (`LDAP`) | LDAP injection |
| Java | `org.springframework.ldap.core.LdapTemplate.lookup/search` (`EVALUATE`) | LDAP / DN injection |

**Review action:** JNDI/LDAP names must not come from untrusted input. For LDAP filters use
escaping (`javax.naming.directory` filter encoding / Spring `LdapEncoder`), and bind variables.

## 4. Insecure Deserialization

| Lang | Sink APIs (category) | Notes |
|------|----------------------|-------|
| Java | `org.yaml.snakeyaml.Yaml.load(InputStream)` (`YAML(d)`) | use `SafeConstructor` |
| Java | `com.fasterxml.jackson...ObjectMapper.readValue` (`OBJECT`) | dangerous with default typing enabled |
| Java | `com.hazelcast.nio.ObjectDataInput.readObject`, `JRLoader.loadObject` (`OBJECT`/`FX`) | native deserialization |
| .NET | `System.Runtime.Serialization.Formatters.Binary.BinaryFormatter.Deserialize` (`FX`) | **banned** — RCE gadget chains |
| .NET | `Newtonsoft.Json.JsonConvert.DeserializeObject<T>` (`SSS`/`SSS`) | unsafe with `TypeNameHandling.All/Auto` |
| .NET | `System.Web.Script.Serialization.JavaScriptSerializer.Deserialize` (`FX`) | unsafe with custom `SimpleTypeResolver` |

**Review action:** never deserialize untrusted bytes into polymorphic types. Flag `BinaryFormatter`
unconditionally; flag Json.NET/Jackson when type-name handling / default typing is enabled.

## 5. SQL / HQL / NoSQL Injection

| Lang | Sink APIs (category) | Safe pattern |
|------|----------------------|--------------|
| Java | `EntityManager.createNativeQuery/createQuery`, `Session.createQuery`, `NativeQuery` (`SQL`/`HQL`) | bind params, not string concat |
| Java | `javax.persistence.Query.setParameter` (`SQL`) | parameter binding is the *fix*; concat in the query string is the bug |
| Java | `javax.jcr.query.QueryManager.createQuery` (`JCR`) | JCR-SQL2 injection |
| .NET | `SqlCommand`/`Microsoft.ApplicationBlocks.Data.SqlHelper.Execute*` (`SQL`) | `SqlParameter` / `AddWithValue` |
| .NET | `Dapper.SqlMapper.Execute(...)` (`SQL`) | use parameter objects, not interpolated SQL |
| .NET | `SqlBulkCopy.DestinationTableName` (`SQL`) | validate table name against allow-list |

**Review action:** the finding is **string-built SQL with tainted data**. Parameterized queries /
ORM bind variables are the sanitizer. Identifiers (table/column) can't be parameterized → allow-list.

## 6. XXE & XPath Injection

| Lang | Sink APIs (category) | Hardening |
|------|----------------------|-----------|
| Java | `DocumentBuilder.parse`, `SAXParser.parse`, `XMLReader.parse`, `Unmarshaller.unmarshal` (`XXE`) | disable DTDs/external entities |
| Java | `*Factory.setFeature(...)` (`FX`, color→XXE) | the **mitigation** rule — verify it disables external entities |
| .NET | `XmlDocument.Load/LoadXml`, `XmlTextReader`, `XmlReader.Create`, `XPathDocument` ctor (`XXE`/`XML`) | set `XmlResolver=null`, `DtdProcessing.Prohibit` |
| Java/.NET | `XmlNode/XmlDocument.SelectNodes/SelectSingleNode`, `XPath.evaluate` (`XPATH`) | parameterize/escape XPath |

**Review action:** for XML parsers, confirm external-entity resolution is disabled (Java:
`disallow-doctype-decl` / `external-general-entities=false`; .NET: `DtdProcessing.Prohibit`,
null `XmlResolver`). Treat enabling/leaving them on as the XXE finding.

## 7. SSRF & Open Redirect

| Lang | Sink APIs (category) | Vulnerability |
|------|----------------------|---------------|
| Java | `org.apache.http...CloseableHttpClient.execute` (`SSRF`), `java.net.URL` ctor (`TEST`) | SSRF |
| .NET | `System.Net.WebRequest.Create`, `HttpClient.BaseAddress`, `System.Uri` ctor (`URI`/`HTTP`) | SSRF |
| .NET | `ControllerBase.Redirect`, `HttpResponse.Redirect`, SignalR `WithUrl` (`URL`/`SSRF`) | open redirect |

**Review action:** SSRF → validate host against an allow-list, block internal IP ranges/metadata
endpoints, disable auto-redirect to other hosts. Open redirect → only allow relative paths or
allow-listed hosts for redirect targets.

## 8. Path Traversal / Arbitrary File Access

| Lang | Sink APIs (category) | Notes |
|------|----------------------|-------|
| Java | `Context.openFileInput/openFileOutput`, `AssetManager.open` (`FILE`/Android) | path from input |
| .NET | `System.IO.{File,Directory,FileInfo,FileStream,StreamReader,StreamWriter}` ctors & ops (`FILE`) | read/write/delete/move |
| .NET | `HttpPostedFile.SaveAs`, `FileUpload.SaveAs` (`FILE`) | upload write path |

**Sanitizers:** Java `FilenameUtils.getName/normalize` (drops `../`); .NET `Path.GetFileName`.
**Review action:** canonicalize (`Path.GetFullPath` / `toRealPath`) **and** verify the result is
still inside the intended base directory. `Path.Combine` does **not** prevent traversal.

## 9. Weak Cryptography

| Lang | Weak / flagged Sinks (category, color) | Required |
|------|----------------------------------------|----------|
| .NET | `DES`, `RC2`, `TripleDES*`, `DESCryptoServiceProvider`, `RC2CryptoServiceProvider` (`CRYPTO` color=-1/weak) | AES-GCM/AES-256 |
| .NET | `SymmetricAlgorithm.set_Mode/set_IV/set_Key/set_Padding` (`CRYPTO`) | review for ECB / static IV / hard-coded key |
| .NET | `Aes/RSA/Rijndael.Create` (`CRYPTO` color=1) | acceptable algo — still check mode/padding/key mgmt |

**Review action:** flag DES/3DES/RC2 and ECB mode, static/zero IVs, and hard-coded keys.
Prefer authenticated encryption (AES-GCM) and KMS-managed keys.

## 10. Weak / Insecure Hashing

| Lang | Weak Sinks (category, color=-1) | Required |
|------|----------------------------------|----------|
| .NET | `MD5`, `SHA1`, `HMACMD5`, `HMACSHA1`, `*CryptoServiceProvider` (`HASH`) | SHA-256+ for integrity |
| .NET | `RIPEMD160`, SHA-256/384/512 + HMAC (`HASH` color=1) | acceptable for integrity, **not** for passwords |

**Review action:** MD5/SHA-1 are broken for security use → 🔴/🟡. Passwords must use a slow KDF
(bcrypt/scrypt/Argon2/PBKDF2), never a raw hash. (.NET `KeyDerivation.Pbkdf2` is the safe path.)

## 11. Weak Randomness

| Lang | Weak Sink (category, color=-1) | Secure replacement |
|------|--------------------------------|--------------------|
| .NET | `System.Random` ctor (`RANDOM`) | `RandomNumberGenerator.GetBytes` / `RNGCryptoServiceProvider` |
| Java | `java.util.Random` (see security-review-guide) | `java.security.SecureRandom` |

**Review action:** any security token / password / key / session id / nonce from a non-CSPRNG = 🔴.

## 12. ReDoS (Regular-Expression Denial of Service)

| Lang | Sinks (category) |
|------|------------------|
| Java | `java.util.regex.Pattern.compile/matcher` (`REGEX`) |
| .NET | `System.Text.RegularExpressions.Regex` ctor / `IsMatch` / `Match` / `Matches` / `Replace` (`REGEX`) |

**Review action:** if either the **pattern** or the **input** is attacker-controlled, check for
catastrophic backtracking (nested quantifiers). Use timeouts (`Regex` `matchTimeout`) and linear-time engines.

## 13. Injection into Mail, Logs, Headers, Output

| Lang | Sinks (category) | Vulnerability |
|------|------------------|---------------|
| Java | `MimeMessage.setSubject/addHeader/setContent`, `InternetAddress` (`MAIL`) | mail header / recipient injection |
| .NET | `System.Net.Mail`/`MailKit`/`MimeKit` message + `SmtpClient.Send` (`MAIL`) | mail injection |
| .NET | `EventLog.WriteEntry`, `LoggerExtensions.Log*`, `Trace`/`Debug` (`LOG`/`DEBUG`) | log forging / injection |
| .NET | `HttpHeaders.Add`, `ContentDisposition.set_FileName` (`HEADER`) | header / response-splitting |
| .NET | `TextWriter.Write/WriteLine`, `Console.Write*` (`OUTPUT`/`CONSOLE`) | output sink — XSS if HTML context |
| .NET | `MvcHtmlString.Create` (`XSS`/`HTML`) | bypasses Razor auto-encoding → XSS |

**Review action:** strip CR/LF from header/log/mail values; HTML-encode before HTML output;
`MvcHtmlString.Create` on tainted data is XSS unless already encoded.

## 14. CORS & Transport

| Lang | Sink (category) | Review action |
|------|-----------------|---------------|
| .NET | `CorsPolicyBuilder.WithOrigins` (`CORS`) | no `*` with credentials; reflect origin only from allow-list |
| .NET | `NetworkCredential` / `WebProxy` ctor (`NET`) | no hard-coded credentials; TLS validation not disabled |
| .NET | `MailService.set_ServerCertificateValidationCallback` (`MAIL`) | flag callbacks that always return `true` |

## 15. Android-specific (Java)

| Sink (category) | Risk |
|-----------------|------|
| `WebView.loadUrl` (`LOADURL`), `addJavascriptInterface` (`JAVASCRIPT`) | untrusted URL / JS bridge RCE |
| `WebSettings.setJavaScriptEnabled`, `setDomStorageEnabled`, `setAllowFileAccess*` | attack surface — verify needed |
| `WebView.setWebContentsDebuggingEnabled(true)` (`DEBUG`) | must be false in release builds |
| `Environment.getExternalStorage*`, `Context.getExternalFilesDir` (`EXTSTORAGE`) | world-readable storage of sensitive data |
| `Context.startActivity(Intent)`, `Intent.setData/putExtra` (`ACTIVITY`/`INTENT`) | intent redirection / injection |
| `ClipboardManager.setPrimaryClip` (`CLIPBOARD`) | leaking sensitive data to clipboard |

---

## Tainted Sources

Data from these APIs is **untrusted** — treat anything derived from them as tainted until sanitized.

**Java** (`INPUT`, `REQUEST`, `ENV`, `CONTEXT`, `CONFIG`, `CLI`, `WS`):
`Request.getParameter`, `ServletInputStream`, `ServletContext.getInitParameter`,
`Environment.getProperty`, `CommandLine.getOptionValue`, `WebSocket TextMessage.getPayload`,
plus deserialized objects (see §4).

**.NET** (`REQUEST`, `INPUT`, `COOKIE`, `CONFIG`, `SQL`, `DATA`, `HEADER`):
`HttpRequest.QueryString/Params/Item/Form`, `IFormFile.FileName`, `IQueryCollection.get_Item`,
`IHeaderDictionary.get_Item`, `HttpCookie.Value`, `Console.ReadLine`, `ConfigurationManager.AppSettings`,
`ConnectionStringSettings`, `DataRow.get_Item` / `DbDataReader.GetString` (second-order / stored taint),
`HttpPostedFile.FileName`, `TextBox.Text`, `WebControls...SelectedValue`.

## Sanitizers & Safe Patterns

A value that passes through one of these *for the matching sink* is no longer tainted:

- **SQL:** parameterized queries / bind variables (`SqlParameter`, `setParameter`, ORM filters).
- **Path:** `FilenameUtils.getName` (Java) / `Path.GetFileName` (.NET) **+** base-directory containment check.
- **HTML/XSS:** `HttpServerUtility.HtmlEncode` / Razor auto-encoding; `org.jsoup.Jsoup.clean(html, Whitelist)`.
- **URL:** `HttpUtility.UrlEncode` / `UrlDecode` (context-correct encoding).
- **LDAP:** filter/DN escaping.
- **XML:** parser hardening features (DTD/external-entity disabled).
- **Unicode:** `java.text.Normalizer.normalize` before validation (prevents normalization bypass).

> Note: some `FX`/`Transform` rules are **propagators**, not sanitizers — e.g. `Path.Combine`,
> `ArrayUtils.addAll`, `Gson.fromJson`, string/`Optional` helpers pass taint through. Don't treat
> a propagator as a fix.

---

## Raw rule files

Exact, exhaustive signatures (every overload + parameter index) are bundled with this skill:

```
assets/taint-rules/java/{rule.txt, rule-basic.txt, rule-advanced.txt}
assets/taint-rules/dotnet/{Rule.txt, Rule-Basic.txt, Rule-Advanced.txt}
```

Grep them to confirm an exact signature or check whether a specific overload is tracked, e.g.:

```bash
grep -n "GroovyShell" assets/taint-rules/java/*.txt
grep -n "BinaryFormatter\|DeserializeObject" assets/taint-rules/dotnet/*.txt
```

Rule-file grammar: blocks are grouped under `#Source` / `#Sink` / `#Transform` / `#Indirect`.
Each entry has `category` (the vulnerability class), `parameters` (`color`: 1=tracked/secure
context, -1=weak/insecure, null=neutral; `objectTracker`; `parameterTrackers`/`parameterMarkers`:
which argument indexes carry taint), and the fully-qualified `Class : returnType method(argTypes)`.
These files are a **snapshot** of `c:\FusionLiteInsight\Rules\` — refresh from there when the SAST
rules are updated.
