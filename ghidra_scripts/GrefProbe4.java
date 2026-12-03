// Probe: list memory blocks, function stats, and decompile addresses that may be mid-function.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.mem.*;
import ghidra.app.decompiler.*;

public class GrefProbe4 extends GhidraScript {
    DecompInterface dec;

    void probe(long va) {
        Address a = toAddr(va);
        MemoryBlock mb = currentProgram.getMemory().getBlock(a);
        println("=== " + a + " block=" + (mb == null ? "none" : mb.getName())
                + " exec=" + (mb != null && mb.isExecute()) + " init=" + (mb != null && mb.isInitialized()));
        Function f = getFunctionContaining(a);
        println("  containing function: " + (f == null ? "none" : f.getName() + " @" + f.getEntryPoint()));
        try {
            byte[] b = new byte[32];
            currentProgram.getMemory().getBytes(a, b);
            StringBuilder h = new StringBuilder();
            for (byte x : b) h.append(String.format("%02x ", x & 0xff));
            println("  bytes: " + h);
        } catch (Exception e) { println("  read fail " + e); }
        if (f != null) {
            DecompileResults res = dec.decompileFunction(f, 60, monitor);
            if (res != null && res.decompileCompleted())
                println(res.getDecompiledFunction().getC());
            else println("  decompile failed");
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        println("function count = " + currentProgram.getFunctionManager().getFunctionCount());
        for (MemoryBlock mb : currentProgram.getMemory().getBlocks())
            println(String.format("block %-10s %s..%s exec=%s", mb.getName(), mb.getStart(), mb.getEnd(), mb.isExecute()));
        for (String s : getScriptArgs()) probe(Long.decode(s));
    }
}
