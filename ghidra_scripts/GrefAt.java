// Decompile the function containing an address.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.app.decompiler.*;

public class GrefAt extends GhidraScript {
    DecompInterface dec;

    void probe(long va) {
        Address a = toAddr(va);
        Function f = getFunctionContaining(a);
        println("VA " + a + " function=" + (f == null ? "none" : f.getName() + " @" + f.getEntryPoint()));
        if (f == null) return;
        println(String.format("body=%d", f.getBody().getNumAddresses()));
        DecompileResults res = dec.decompileFunction(f, 120, monitor);
        if (res != null && res.decompileCompleted()) {
            String c = res.getDecompiledFunction().getC();
            if (c != null) for (String l : c.split("\n")) println("|" + l);
        } else {
            println("decompile failed");
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) probe(Long.decode(s));
    }
}
