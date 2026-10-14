// FindSecrets.java — Ghidra headless script
// Searches decompiled code for hardcoded credentials, API keys, and secrets.
// Usage: analyzeHeadless ... -postScript FindSecrets.java <output-dir>

import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.listing.*;
import java.io.*;
import java.util.regex.*;

public class FindSecrets extends GhidraScript {

    private static final String[][] PATTERNS = {
        {"AWS Access Key",     "AKIA[0-9A-Z]{16}"},
        {"Firebase API Key",   "AIza[0-9A-Za-z\\-_]{35}"},
        {"Stripe Secret",      "sk_(live|test)_[0-9a-zA-Z]{24,}"},
        {"Stripe Publishable", "pk_(live|test)_[0-9a-zA-Z]{24,}"},
        {"SendGrid API Key",   "SG\\.[A-Za-z0-9\\-_]{22}\\.[A-Za-z0-9\\-_]{43}"},
        {"Slack Token",        "xox[bpors]-[0-9]{10,}"},
        {"JWT Token",          "eyJ[A-Za-z0-9_-]{10,}\\.eyJ[A-Za-z0-9_-]{10,}\\."},
        {"Private Key",        "-----BEGIN (RSA |EC )?PRIVATE KEY-----"},
        {"Firebase URL",       "https://[a-z0-9-]+\\.firebaseio\\.com"},
        {"Generic Password",   "password\\s*=\\s*\"[^\"]{4,}\""},
        {"Generic Secret",     "secret\\s*=\\s*\"[^\"]{4,}\""},
        {"Generic API Key",    "api[_-]?key\\s*=\\s*\"[^\"]{8,}\""},
        {"Hardcoded Bearer",   "Bearer\\s+[A-Za-z0-9\\-_.]{20,}"},
        {"Twilio SID",         "AC[0-9a-f]{32}"},
        {"Google OAuth",       "[0-9]+-[a-z0-9]+\\.apps\\.googleusercontent\\.com"},
    };

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        String outputDir = args.length > 0 ? args[0] : "/tmp/ghidra-output";

        File outDir = new File(outputDir);
        outDir.mkdirs();

        DecompInterface decomp = new DecompInterface();
        decomp.openProgram(currentProgram);

        PrintWriter writer = new PrintWriter(new FileWriter(new File(outDir, "secrets-found.txt")));
        int findings = 0;

        FunctionIterator funcs = currentProgram.getFunctionManager().getFunctions(true);
        while (funcs.hasNext() && !monitor.isCancelled()) {
            Function func = funcs.next();
            DecompileResults results = decomp.decompileFunction(func, 30, monitor);
            if (!results.decompileCompleted()) continue;

            String code = results.getDecompiledFunction().getC();
            for (String[] pat : PATTERNS) {
                Matcher m = Pattern.compile(pat[1]).matcher(code);
                while (m.find()) {
                    String matched = m.group();
                    if (matched.length() > 80) matched = matched.substring(0, 80) + "...";
                    writer.println("[" + pat[0] + "] in " + func.getName()
                            + " @ " + func.getEntryPoint() + ": " + matched);
                    findings++;
                }
            }
        }

        writer.close();
        decomp.dispose();
        println("Secret scan complete: " + findings + " findings");
    }
}
