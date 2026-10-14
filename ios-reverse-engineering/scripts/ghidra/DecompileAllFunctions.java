// DecompileAllFunctions.java — Ghidra headless script
// Decompiles all functions (or security-targeted subset) to pseudo-C output.
// Usage: analyzeHeadless ... -postScript DecompileAllFunctions.java <output-dir> [--security-only]

import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import java.io.*;
import java.util.*;

public class DecompileAllFunctions extends GhidraScript {

    private static final String[] SECURITY_KEYWORDS = {
        "auth", "login", "password", "token", "secret", "key", "crypt",
        "encrypt", "decrypt", "hash", "sign", "verify", "certificate",
        "keychain", "biometric", "pin", "credential", "session", "oauth"
    };

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        String outputDir = args.length > 0 ? args[0] : "/tmp/ghidra-output";
        boolean securityOnly = args.length > 1 && args[1].equals("--security-only");

        File outDir = new File(outputDir);
        outDir.mkdirs();

        DecompInterface decomp = new DecompInterface();
        decomp.openProgram(currentProgram);

        FunctionManager funcMgr = currentProgram.getFunctionManager();
        FunctionIterator funcs = funcMgr.getFunctions(true);

        PrintWriter writer = new PrintWriter(new FileWriter(
            new File(outDir, securityOnly ? "decompiled-security.c" : "decompiled-all.c")));

        int count = 0;
        int total = 0;

        while (funcs.hasNext() && !monitor.isCancelled()) {
            Function func = funcs.next();
            total++;
            String funcName = func.getName().toLowerCase();

            if (securityOnly) {
                boolean match = false;
                for (String kw : SECURITY_KEYWORDS) {
                    if (funcName.contains(kw)) { match = true; break; }
                }
                if (!match) continue;
            }

            DecompileResults results = decomp.decompileFunction(func, 30, monitor);
            if (results.decompileCompleted()) {
                ClangTokenGroup tokens = results.getCCodeMarkup();
                if (tokens != null) {
                    writer.println("// ═══ " + func.getName() + " @ " + func.getEntryPoint() + " ═══");
                    writer.println(results.getDecompiledFunction().getC());
                    writer.println();
                    count++;
                }
            }
        }

        writer.close();
        decomp.dispose();
        println("Decompiled " + count + "/" + total + " functions"
                + (securityOnly ? " (security-targeted)" : ""));
    }
}
