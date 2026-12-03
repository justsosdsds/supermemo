// Create a function at the given address (if missing) and decompile it.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;

public class MakeFn extends GhidraScript {
    public void run() throws Exception {
        DecompInterface dec = new DecompInterface();
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) {
            long va = Long.decode(s);
            Address a = toAddr(va);
            Function f = getFunctionContaining(a);
            if (f == null) {
                f = createFunction(a, "postpone_" + Long.toHexString(va));
                println("created function at " + a + " -> " + (f == null ? "FAILED" : f.getName()));
            } else {
                println("existing function " + f.getName() + " @" + f.getEntryPoint());
            }
            if (f == null) continue;
            DecompileResults res = dec.decompileFunction(f, 180, monitor);
            if (res != null && res.decompileCompleted()) {
                String c = res.getDecompiledFunction().getC();
                if (c != null) for (String l : c.split("\n")) println("|" + l);
            } else {
                println("decompile failed: " + (res == null ? "null" : res.getErrorMessage()));
            }
        }
    }
}
