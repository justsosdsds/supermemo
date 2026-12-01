// Probe 3: explicit functions + refs near resource-string records.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.ReferenceIterator;
import java.io.*;
import java.util.*;

public class WlProbe3 extends GhidraScript {

    private long[] TARGETS = {
        0xa6bd10L, 0xa5ef4cL, 0xa5cc28L, 0xa54814L, 0xa5467cL,
        0xa6bd08L, 0xa5ef44L, 0xa5cc20L, 0xa5480cL, 0xa54674L
    };

    private long[] FUNCS = {
        0xa82ae8L, 0xa86b4cL, 0xa73224L, 0xa57710L, 0xa665d4L,
        0xa875fcL, 0xa85d70L, 0xa6374cL, 0xa876e0L
    };

    @Override
    public void run() throws Exception {
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(
                "F:\\Projects\\逆向\\work\\wl16\\wl_decomp3.txt")));
        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);

        pw.println("########## refs near resource-string records");
        for (long t : TARGETS) {
            pw.println("--- near 0x" + Long.toHexString(t));
            for (long a = t - 20; a <= t + 4; a++) {
                ReferenceIterator it = currentProgram.getReferenceManager()
                        .getReferencesTo(toAddr(a));
                while (it.hasNext()) {
                    Reference r = it.next();
                    Function f = getFunctionContaining(r.getFromAddress());
                    pw.println("    to 0x" + Long.toHexString(a) + " from " + r.getFromAddress() +
                            " in " + (f == null ? "<none>" : f.getEntryPoint().toString()));
                }
            }
        }

        pw.println("\n########## explicit functions");
        for (long ep : FUNCS) {
            Function f = getFunctionAt(toAddr(ep));
            pw.println("\n\n==================================================");
            pw.println("=== FUN_" + Long.toHexString(ep) + " body=" +
                    (f == null ? "?" : f.getBody().getNumAddresses()));
            pw.println("==================================================");
            if (f == null) { pw.println("(none)"); continue; }
            DecompileResults r = d.decompileFunction(f, 300, monitor);
            if (r != null && r.decompileCompleted()) {
                pw.println(r.getDecompiledFunction().getC());
            } else {
                pw.println("failed");
            }
        }
        d.dispose();
        pw.close();
        println("done");
    }
}
