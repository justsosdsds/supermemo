// Probe 8: auto-sort implementation (topic proportion mixing).
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.listing.Function;
import java.io.*;

public class WlProbe8 extends GhidraScript {
    @Override
    public void run() throws Exception {
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(
                "F:\\Projects\\逆向\\work\\wl16\\wl_decomp8.txt")));
        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);
        long[] fns = {0x96a110L, 0x94f15cL};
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
