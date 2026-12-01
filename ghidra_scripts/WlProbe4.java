// Probe 4: workload read/write per day, element data, list helpers.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import java.io.*;

public class WlProbe4 extends GhidraScript {

    private long[] FUNCS = {
        0xa6bad4L, 0xa5eddcL, 0xa5ca6cL, 0xa6f6e4L, 0xa9ac54L,
        0xa82a7cL, 0xa71868L, 0xa87934L, 0xa87004L, 0xa8769cL,
        0xa5483cL, 0xa63040L
    };

    @Override
    public void run() throws Exception {
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(
                "F:\\Projects\\逆向\\work\\wl16\\wl_decomp4.txt")));
        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);
        for (long ep : FUNCS) {
            Function f = getFunctionAt(toAddr(ep));
            pw.println("\n\n==================================================");
            pw.println("=== FUN_" + Long.toHexString(ep) + " body=" +
                    (f == null ? "?" : f.getBody().getNumAddresses()));
            pw.println("==================================================");
            if (f == null) { pw.println("(none)"); continue; }
            DecompileResults r = d.decompileFunction(f, 300, monitor);
            if (r != null && r.decompileCompleted()) pw.println(r.getDecompiledFunction().getC());
            else pw.println("failed");
        }
        d.dispose();
        pw.close();
        println("done");
    }
}
