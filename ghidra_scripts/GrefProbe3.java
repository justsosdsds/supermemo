// Decompile given function addresses and dump a byte region.
// args: [hexdumpStart hexdumpLen] [addr1 addr2 ...]
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.program.model.mem.*;
import ghidra.app.decompiler.*;

public class GrefProbe3 extends GhidraScript {
    DecompInterface dec;

    void hexdump(long start, int len) {
        try {
            byte[] buf = new byte[len];
            currentProgram.getMemory().getBytes(toAddr(start), buf);
            for (int i = 0; i < len; i += 16) {
                StringBuilder h = new StringBuilder();
                StringBuilder a = new StringBuilder();
                for (int j = 0; j < 16 && i + j < len; j++) {
                    int v = buf[i + j] & 0xff;
                    h.append(String.format("%02x ", v));
                    a.append(v >= 32 && v < 127 ? (char) v : '.');
                }
                println(String.format("%08x  %-48s %s", start + i, h.toString(), a.toString()));
            }
        } catch (Exception e) { println("hexdump fail " + e); }
    }

    void decomp(long va) {
        Address a = toAddr(va);
        Function f = getFunctionAt(a);
        if (f == null) f = getFunctionContaining(a);
        if (f == null) {
            println("no function at " + a);
            disassemble(a);
            f = getFunctionAt(a);
        }
        if (f == null) { println("still no function at " + a); return; }
        println("\n===== FUNCTION " + f.getName() + " @ " + f.getEntryPoint() + " =====");
        DecompileResults res = dec.decompileFunction(f, 60, monitor);
        if (res != null && res.decompileCompleted()) {
            println(res.getDecompiledFunction().getC());
        } else {
            println("decompile failed");
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        String[] args = getScriptArgs();
        for (int i = 0; i < args.length; i++) {
            if (args[i].startsWith("dump:")) {
                String[] parts = args[i].substring(5).split(":");
                hexdump(Long.decode(parts[0]), Integer.decode(parts[1]));
            } else {
                decomp(Long.decode(args[i]));
            }
        }
    }
}
