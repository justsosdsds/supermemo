// TbProbe.java - Toolbar reverse probe.
// Questions:
//   1. Are TToolButtons created dynamically (a factory loop referencing TToolButton.Create),
//      or only streamed from the DFM resource by the VCL form loader?
//   2. Does any code toggle NavBar/LearnBar button visibility at runtime?
// Method: scan memory for the button/toolbar/handler name strings (ASCII + UTF-16),
// report every referencing function, and decompile a bounded set. Look for
// TToolButton.Create / SetVisible / CreateControl style calls in the pseudocode.
import ghidra.app.script.GhidraScript;
import ghidra.app.decompiler.*;
import ghidra.program.model.address.Address;
import ghidra.program.model.mem.Memory;
import ghidra.program.model.mem.MemoryBlock;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.ReferenceIterator;
import java.io.*;
import java.util.*;

public class TbProbe extends GhidraScript {

    private Map<Long, String> hits = new LinkedHashMap<>();
    private Map<Long, String> hitText = new LinkedHashMap<>();

    private static final String[] KEYWORDS = {
        // toolbar / container component names
        "NavBar", "LearnBar", "LearnPanel", "CaptionPanel",
        // a representative spread of NavBar + LearnBar button names
        "PickCollection", "ContentsBtn", "SearchBtn", "BackBtn", "ForwardBtn",
        "HistoryBtn", "HomeB", "PElementB", "ParentB", "NElementB", "EndB",
        "FindBtn", "ReplaceBtn", "ReferenceBtn", "ToolsBtn", "MailBtn",
        "CommanderBtn", "DownloadBtn", "LayoutsBtn", "HelpBtn",
        "LinkConceptBtn", "DefaultConceptBtn", "ConceptEdit",
        "ComputePasswordBtn", "ToolButton25",
        "AddNoteBtn", "ExtractButton", "ClozeButton", "ImportBtn", "LearnBarHelp",
        // class names (factory signal)
        "TToolButton", "TToolBar", "TToolButtonClass",
        // distinctive hints (DFM-only unless re-set in code)
        "Pick a collection from the list of favorites",
        "View or modify the knowledge tree",
        // event-handler method names (bound via RTTI method table)
        "FormCreate", "NavBarResize", "PickCollectionClick", "NavigationButtonClick",
        "ComputePasswordBtnClick"
    };

    private void addHit(long addr, String kw, String text) {
        if (!hits.containsKey(addr)) {
            hits.put(addr, kw);
            hitText.put(addr, text);
        }
    }

    private void scan(byte[] data, long base) {
        for (String kw : KEYWORDS) {
            byte[] pat = new byte[kw.length() * 2];
            for (int i = 0; i < kw.length(); i++) {
                pat[i * 2] = (byte) kw.charAt(i);
                pat[i * 2 + 1] = 0;
            }
            int idx = 0;
            while ((idx = indexOf(data, pat, idx)) >= 0) {
                addHit(base + idx, kw, "U16:" + kw);
                idx += 2;
            }
            byte[] patA = kw.getBytes();
            idx = 0;
            while ((idx = indexOf(data, patA, idx)) >= 0) {
                addHit(base + idx, kw, "A:" + kw);
                idx += 1;
            }
        }
    }

    private static int indexOf(byte[] hay, byte[] needle, int from) {
        outer:
        for (int i = from; i <= hay.length - needle.length; i++) {
            for (int j = 0; j < needle.length; j++) {
                if (hay[i + j] != needle[j]) continue outer;
            }
            return i;
        }
        return -1;
    }

    @Override
    public void run() throws Exception {
        String outPath = "F:\\Projects\\逆向\\work\\toolbar\\tb_decomp.txt";
        PrintWriter pw = new PrintWriter(new BufferedWriter(new FileWriter(outPath)));
        pw.println("=== " + currentProgram.getName() + "  functions=" +
                currentProgram.getFunctionManager().getFunctionCount());

        Memory mem = currentProgram.getMemory();
        for (MemoryBlock b : mem.getBlocks()) {
            if (!b.isInitialized()) continue;
            byte[] data = new byte[(int) b.getSize()];
            b.getBytes(b.getStart(), data);
            scan(data, b.getStart().getOffset());
        }
        pw.println("string hits: " + hits.size());

        DecompInterface d = new DecompInterface();
        d.openProgram(currentProgram);

        // collect functions that reference any hit
        Set<Long> funcs = new LinkedHashSet<>();
        Map<Long, List<String>> fnHits = new HashMap<>();
        Map<Long, Integer> codeRefsByKw = new HashMap<>();
        List<Long> addrs = new ArrayList<>(hits.keySet());
        Collections.sort(addrs);
        for (long a : addrs) {
            Address addr = toAddr(a);
            ReferenceIterator it = currentProgram.getReferenceManager().getReferencesTo(addr);
            int codeFnRefs = 0;
            StringBuilder refsb = new StringBuilder();
            while (it.hasNext()) {
                Reference r = it.next();
                Address from = r.getFromAddress();
                Function f = getFunctionContaining(from);
                if (f != null) {
                    codeFnRefs++;
                    long ep = f.getEntryPoint().getOffset();
                    funcs.add(ep);
                    fnHits.computeIfAbsent(ep, k -> new ArrayList<>()).add(hitText.get(a));
                    refsb.append("  fn ").append(f.getName()).append("@0x")
                         .append(Long.toHexString(ep)).append(" ");
                }
            }
            pw.println("--- 0x" + Long.toHexString(a) + "  " + hitText.get(a) +
                    "  codeFnRefs=" + codeFnRefs + refsb);
        }

        pw.println("\n\n########## DECOMPILED FUNCTIONS REFERENCING TOOLBAR STRINGS: " + funcs.size());
        int cnt = 0;
        for (long ep : funcs) {
            if (cnt++ >= 40) { pw.println("... truncated at 40"); break; }
            Function f = getFunctionAt(toAddr(ep));
            pw.println("\n\n==================================================================");
            pw.println("=== FUN_" + Long.toHexString(ep) + " name=" + (f == null ? "?" : f.getName()) +
                    " matched=" + fnHits.get(ep));
            pw.println("==================================================================");
            if (f == null) { pw.println("(no function)"); continue; }
            DecompileResults r = d.decompileFunction(f, 120, monitor);
            if (r != null && r.decompileCompleted()) {
                String c = r.getDecompiledFunction().getC();
                // annotate lines that look like creation or visibility toggling
                for (String ln : c.split("\n")) {
                    String low = ln.toLowerCase();
                    if (low.contains("create") || low.contains("visible") ||
                        low.contains("setvisible") || low.contains("freeandnil") ||
                        low.contains("ttoolbutton") || low.contains("ttoolbar")) {
                        pw.println("   [SIGNAL] " + ln.trim());
                    }
                }
                pw.println(c);
            } else {
                pw.println("decompile failed: " + (r == null ? "null" : r.getErrorMessage()));
            }
        }
        d.dispose();
        pw.close();
        println("wrote " + outPath);
    }
}
