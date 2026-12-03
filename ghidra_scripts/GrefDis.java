// Disassemble a range / follow jmp thunks, then decompile the final function.
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.*;
import ghidra.program.model.listing.*;
import ghidra.app.decompiler.*;

public class GrefDis extends GhidraScript {
    DecompInterface dec;

    void show(long va, int n) {
        Address a = toAddr(va);
        println("DUMP VA " + a);
        Listing lst = currentProgram.getListing();
        Instruction ins = lst.getInstructionAt(a);
        if (ins == null) {
            try { disassemble(a); } catch (Exception e) { println("disasm fail " + e); }
            ins = lst.getInstructionAt(a);
        }
        Instruction cur = ins;
        for (int i = 0; i < n && cur != null; i++) {
            println("  " + cur.getAddress() + "  " + cur.toString());
            cur = cur.getNext();
        }
        Function f = getFunctionContaining(a);
        println("  function=" + (f == null ? "none" : f.getName() + "@" + f.getEntryPoint()));
        if (f != null) {
            DecompileResults res = dec.decompileFunction(f, 120, monitor);
            if (res != null && res.decompileCompleted()) {
                for (String l : res.getDecompiledFunction().getC().split("\n")) println("  |" + l);
            }
        }
    }

    public void run() throws Exception {
        dec = new DecompInterface();
        dec.openProgram(currentProgram);
        for (String s : getScriptArgs()) show(Long.decode(s), 60);
    }
}
