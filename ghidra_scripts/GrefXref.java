// Find call/xref sites of an address and decompile the containing functions (dedup).
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.symbol.*;
import ghidra.app.decompiler.*;
import java.util.*;

public class GrefXref extends GhidraScript {
    DecompInterface dec;

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) {
            Address a = toAddr(Long.decode(s));
            println("===== xrefs to " + a);
            Set<Long> seen = new HashSet<>();
            ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(a);
            while (it.hasNext()) {
                Reference r = it.next();
                Address from = r.getFromAddress();
                Function f = getFunctionContaining(from);
                println(String.format("  from %s type=%s func=%s @%s",
                        from, r.getReferenceType(), f == null ? "none" : f.getName(),
                        f == null ? "-" : f.getEntryPoint().toString()));
                if (f != null && seen.add(f.getEntryPoint().getOffset())) {
                    DecompileResults res = dec.decompileFunction(f, 120, monitor);
                    if (res != null && res.decompileCompleted()) {
                        String[] ls = res.getDecompiledFunction().getC().split("\n");
                        for (int i = 0; i < ls.length && i < 130; i++) println("    |" + ls[i]);
                    }
                }
            }
        }
    }
}
