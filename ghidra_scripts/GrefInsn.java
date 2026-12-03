// Dump instructions of functions.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.app.decompiler.*;

public class GrefInsn extends GhidraScript {
    DecompInterface dec;

    void dump(long va, int max) {
        Address a = toAddr(va);
        Function f = getFunctionContaining(a);
        if (f == null) { println("no function for " + a); return; }
        println("\n===== " + f.getName() + " @ " + f.getEntryPoint() + " body=" + f.getBody().getNumAddresses() + " =====");
        Listing lst = currentProgram.getListing();
        InstructionIterator it = lst.getInstructions(f.getBody(), true);
        int n = 0;
        while (it.hasNext() && n < max) {
            Instruction i = it.next();
            println(String.format("%s  %-40s %s", i.getAddress(), i.toString(), ""));
            n++;
        }
        // also decompile attempt with timeout
        DecompileResults res = dec.decompileFunction(f, 120, monitor);
        if (res != null && res.decompileCompleted()) {
            String c = res.getDecompiledFunction().getC();
            println("--- C (" + (c == null ? 0 : c.length()) + " chars) ---");
            if (c != null && c.length() > 0) println(c);
        } else {
            println("decompile: " + (res == null ? "null" : res.getErrorMessage()));
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) dump(Long.decode(s), 80);
    }
}
