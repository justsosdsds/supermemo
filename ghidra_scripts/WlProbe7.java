// Probe 7: the consumer of Topic Proportion / Item Sorting / Topic Sorting.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.listing.Function;
import java.io.*;

public class WlProbe7 extends GhidraScript {
    @Override
    public void run() throws Exception {
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(
                "F:\\Projects\\逆向\\work\\wl16\\wl_decomp7.txt")));
        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);
        long[] fns = {0xa660e0L, 0xa65d18L, 0xa65f00L};
        for (long ep : fns) {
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
        println("done");
    }
}
