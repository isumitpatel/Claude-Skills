// ExportStringXrefs.java — Ghidra headless script
// Exports all strings with cross-references, categorized by type (URLs, auth, crypto, cloud).
// Usage: analyzeHeadless ... -postScript ExportStringXrefs.java <output-dir>

import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.*;
import ghidra.program.model.data.*;
import ghidra.program.model.address.*;
import ghidra.program.model.symbol.*;
import java.io.*;
import java.util.regex.*;

public class ExportStringXrefs extends GhidraScript {

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        String outputDir = args.length > 0 ? args[0] : "/tmp/ghidra-output";

        File outDir = new File(outputDir);
        outDir.mkdirs();

        PrintWriter urlWriter = new PrintWriter(new FileWriter(new File(outDir, "xref-urls.txt")));
        PrintWriter authWriter = new PrintWriter(new FileWriter(new File(outDir, "xref-auth.txt")));
        PrintWriter cryptoWriter = new PrintWriter(new FileWriter(new File(outDir, "xref-crypto.txt")));
        PrintWriter cloudWriter = new PrintWriter(new FileWriter(new File(outDir, "xref-cloud.txt")));
        PrintWriter allWriter = new PrintWriter(new FileWriter(new File(outDir, "xref-all-strings.txt")));

        DataIterator dataIter = currentProgram.getListing().getDefinedData(true);
        ReferenceManager refMgr = currentProgram.getReferenceManager();
        int total = 0;

        while (dataIter.hasNext() && !monitor.isCancelled()) {
            Data data = dataIter.next();
            if (!data.hasStringValue()) continue;

            String value = data.getDefaultValueRepresentation();
            if (value == null || value.length() < 4) continue;
            value = value.replaceAll("^\"|\"$", "");

            // Get cross-references
            Reference[] refs = refMgr.getReferencesTo(data.getAddress());
            StringBuilder xrefStr = new StringBuilder();
            for (Reference ref : refs) {
                Function func = currentProgram.getFunctionManager().getFunctionContaining(ref.getFromAddress());
                if (func != null) {
                    xrefStr.append(func.getName()).append(" ");
                }
            }
            String xrefs = xrefStr.toString().trim();
            if (xrefs.isEmpty()) xrefs = "(no xrefs)";

            String line = value + " | xrefs: " + xrefs;
            allWriter.println(line);
            total++;

            // Categorize
            if (value.matches(".*https?://.*")) urlWriter.println(line);
            if (value.matches("(?i).*(password|token|bearer|auth|secret|key|credential|oauth|jwt).*")) authWriter.println(line);
            if (value.matches("(?i).*(crypt|aes|rsa|hash|md5|sha|hmac|cipher|sign|pbkdf).*")) cryptoWriter.println(line);
            if (value.matches("(?i).*(firebase|aws|amazon|google|azure|stripe|twilio|sentry|segment).*")) cloudWriter.println(line);
        }

        urlWriter.close();
        authWriter.close();
        cryptoWriter.close();
        cloudWriter.close();
        allWriter.close();
        println("String xref export: " + total + " strings processed");
    }
}
