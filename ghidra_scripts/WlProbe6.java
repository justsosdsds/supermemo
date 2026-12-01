// Probe 6: xrefs to the globals holding Item Sorting / Topic Sorting / Topic Proportion.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.ReferenceIterator;
import java.io.*;
import java.util.*;

public class WlProbe6 extends GhidraScript {

    @Override
    public void run() throws Exception {
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(
                "F:\\Projects\\逆向\\work\\wl16\\wl_decomp6.txt")));
        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);

        long[] globals = {0xc1e370L, 0xc1d400L, 0xc1db4cL};
        String[] names = {"Topic Proportion", "Item Sorting", "Topic Sorting"};

        Set<Long> funcs = new LinkedHashSet<>();
        for (int i = 0; i < globals.length; i++) {
            pw.println("--- global 0x" + Long.toHexString(globals[i]) + "  " + names[i]);
            ReferenceIterator it = currentProgram.getReferenceManager()
                    .getReferencesTo(toAddr(globals[i]));
            while (it.hasNext()) {
                Reference r = it.next();
                Function f = getFunctionContaining(r.getFromAddress());
                pw.println("    from " + r.getFromAddress() + " " + r.getReferenceType() +
                        " in " + (f == null ? "<none>" : f.getEntryPoint().toString()));
                if (f != null) funcs.add(f.getEntryPoint().getOffset());
            }
        }

        pw.println("\n########## FUNCS: " + funcs.size());
        for (long ep : funcs) {
            Function f = getFunctionAt(toAddr(ep));
            pw.println("\n\n=========================");
            pw.println("=== FUN_" + Long.toHexString(ep) + " body=" +
                    (f == null ? "?" : f.getBody().getNumAddresses()));
            pw.println("=========================");
            if (f == null) continue;
            DecompileResults r = d.decompileFunction(f, 300, monitor);
            if (r != null && r.decompileCompleted()) pw.println(r.getDecompiledFunction().getC());
            else pw.println("failed");
        }
        d.dispose();
        pw.close();
        println("done funcs=" + funcs.size());
    }
}
