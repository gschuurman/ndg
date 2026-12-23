/* ndg_addneeded IN OUT NAME — write a copy of the x86-64 shared library IN to OUT with one extra DT_NEEDED entry NAME
 * (an absolute path), so the dynamic loader maps NAME into every program that loads IN, from the very start.
 * Used by fastboot/_early.sh at boot, on the car's OWN library (sha256-checked by the caller), output in RAM (/run);
 * the copy is then bind-mounted over the original. Nothing on /app is written, and NDG never ships a vendor file.
 *
 * Why not LD_PRELOAD: AppProjection/vbtd run with a Smack exec label (SMACK64EXEC) -> AT_SECURE -> LD_PRELOAD ignored.
 * DT_NEEDED with an absolute path is honoured in secure mode.
 *
 * How (no file layout change for anything already there):
 *   - the input's PT_NOTE program header (only build-id: never used at run time) becomes a NEW PT_LOAD (RW) that maps
 *     a blob appended at the end of the file (page aligned, placed after the highest existing segment);
 *   - blob = a copy of .dynstr + NAME, then a copy of .dynamic with DT_NEEDED(NAME) after the existing DT_NEEDED
 *     entries and DT_STRTAB/DT_STRSZ pointing at the new string table (old string offsets stay valid);
 *   - PT_DYNAMIC points at the new .dynamic (writable: ld.so relocates d_ptr values in place).
 * Refuses (exit 2, OUT not written) on anything unexpected. Exit 0 = OUT written and self-checked.
 */
#define _GNU_SOURCE
#include <elf.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define PG 0x1000UL
static int die(const char *m) { fprintf(stderr, "ndg_addneeded: REFUSED: %s\n", m); return 2; }
static uint64_t up(uint64_t v, uint64_t a) { return (v + a - 1) & ~(a - 1); }

int main(int argc, char **argv) {
    if (argc != 4 || argv[3][0] != '/') { fprintf(stderr, "usage: ndg_addneeded IN OUT /abs/path/lib.so\n"); return 1; }
    int fd = open(argv[1], O_RDONLY); if (fd < 0) return die("cannot open IN");
    struct stat st; if (fstat(fd, &st) || st.st_size < (off_t)sizeof(Elf64_Ehdr) || st.st_size > 64 * 1024 * 1024) return die("IN size");
    size_t sz = (size_t)st.st_size; uint8_t *f = malloc(sz); if (!f) return die("oom");
    size_t got = 0; while (got < sz) { ssize_t r = read(fd, f + got, sz - got); if (r <= 0) return die("read IN"); got += (size_t)r; }
    close(fd);
    Elf64_Ehdr *eh = (Elf64_Ehdr *)f;
    if (memcmp(eh->e_ident, ELFMAG, SELFMAG) || eh->e_ident[EI_CLASS] != ELFCLASS64 || eh->e_ident[EI_DATA] != ELFDATA2LSB ||
        eh->e_type != ET_DYN || eh->e_machine != EM_X86_64 || eh->e_phentsize != sizeof(Elf64_Phdr)) return die("not an x86-64 ELF shared library");
    if (eh->e_phoff + (uint64_t)eh->e_phnum * sizeof(Elf64_Phdr) > sz) return die("phdrs out of file");
    Elf64_Phdr *ph = (Elf64_Phdr *)(f + eh->e_phoff);
    int idyn = -1, inote = -1, lastload = -1; uint64_t vend = 0;
    for (int i = 0; i < eh->e_phnum; i++) {
        if (ph[i].p_type == PT_LOAD) { lastload = i; if (ph[i].p_vaddr + ph[i].p_memsz > vend) vend = ph[i].p_vaddr + ph[i].p_memsz; }
        else if (ph[i].p_type == PT_DYNAMIC) idyn = i;
        else if (ph[i].p_type == PT_NOTE && inote < 0) inote = i;
    }
    if (idyn < 0 || inote < 0 || lastload < 0) return die("no PT_DYNAMIC / PT_NOTE / PT_LOAD");
    if (inote < lastload) return die("PT_NOTE before the last PT_LOAD (load order would not ascend)");
    /* vaddr -> file offset through the PT_LOADs */
    #define V2O(v, n, out) do { out = (uint64_t)-1; for (int _i = 0; _i < eh->e_phnum; _i++) if (ph[_i].p_type == PT_LOAD && \
        (v) >= ph[_i].p_vaddr && (v) + (n) <= ph[_i].p_vaddr + ph[_i].p_filesz) { out = (v) - ph[_i].p_vaddr + ph[_i].p_offset; break; } } while (0)
    if (ph[idyn].p_offset + ph[idyn].p_filesz > sz) return die("dynamic out of file");
    Elf64_Dyn *dyn = (Elf64_Dyn *)(f + ph[idyn].p_offset); size_t ndyn = ph[idyn].p_filesz / sizeof(Elf64_Dyn);
    uint64_t strtab = 0, strsz = 0; size_t nused = 0, lastneeded = (size_t)-1;
    for (size_t i = 0; i < ndyn; i++) {
        if (dyn[i].d_tag == DT_NULL) { nused = i; break; }
        if (dyn[i].d_tag == DT_STRTAB) strtab = dyn[i].d_un.d_ptr;
        if (dyn[i].d_tag == DT_STRSZ) strsz = dyn[i].d_un.d_val;
        if (dyn[i].d_tag == DT_NEEDED) lastneeded = i;
    }
    if (!nused || !strtab || !strsz || lastneeded == (size_t)-1) return die("dynamic table incomplete");
    uint64_t stroff; V2O(strtab, strsz, stroff); if (stroff == (uint64_t)-1) return die("strtab not in a PT_LOAD");
    const char *name = argv[3]; size_t nl = strlen(name) + 1;
    for (size_t i = 0; i < nused; i++) if (dyn[i].d_tag == DT_NEEDED && dyn[i].d_un.d_val < strsz &&
        !strcmp((char *)f + stroff + dyn[i].d_un.d_val, name)) return die("already has this DT_NEEDED");
    /* blob layout */
    uint64_t boff = up(sz, PG), bvad = up(vend, PG);          /* both page aligned -> offset % align == vaddr % align */
    uint64_t nstrsz = strsz + nl, doff = up(nstrsz, 16);
    size_t nnew = nused + 1 + 2;                               /* +NEEDED, +DT_NULL, +1 spare DT_NULL */
    uint64_t blen = doff + nnew * sizeof(Elf64_Dyn);
    uint8_t *o = calloc(1, boff + blen); if (!o) return die("oom");
    memcpy(o, f, sz);
    uint8_t *b = o + boff;
    memcpy(b, f + stroff, strsz); memcpy(b + strsz, name, nl);
    Elf64_Dyn *nd = (Elf64_Dyn *)(b + doff); size_t k = 0;
    for (size_t i = 0; i < nused; i++) {
        nd[k] = dyn[i];
        if (nd[k].d_tag == DT_STRTAB) nd[k].d_un.d_ptr = bvad;
        if (nd[k].d_tag == DT_STRSZ) nd[k].d_un.d_val = nstrsz;
        k++;
        if (i == lastneeded) { nd[k].d_tag = DT_NEEDED; nd[k].d_un.d_val = strsz; k++; }
    }
    nd[k].d_tag = DT_NULL; nd[k + 1].d_tag = DT_NULL;
    Elf64_Phdr *oph = (Elf64_Phdr *)(o + eh->e_phoff);
    oph[inote].p_type = PT_LOAD; oph[inote].p_flags = PF_R | PF_W; oph[inote].p_offset = boff;
    oph[inote].p_vaddr = oph[inote].p_paddr = bvad; oph[inote].p_filesz = oph[inote].p_memsz = blen; oph[inote].p_align = PG;
    oph[idyn].p_offset = boff + doff; oph[idyn].p_vaddr = oph[idyn].p_paddr = bvad + doff;
    oph[idyn].p_filesz = oph[idyn].p_memsz = nnew * sizeof(Elf64_Dyn);
    /* self-check: re-read what we wrote */
    Elf64_Dyn *cd = (Elf64_Dyn *)(o + oph[idyn].p_offset); int hit = 0, nstr = 0;
    for (size_t i = 0; cd[i].d_tag != DT_NULL; i++) {
        if (cd[i].d_tag == DT_STRTAB) nstr += cd[i].d_un.d_ptr == bvad;
        if (cd[i].d_tag == DT_NEEDED && !strcmp((char *)b + cd[i].d_un.d_val, name)) hit++;
    }
    if (hit != 1 || nstr != 1) return die("self-check failed");
    char tmp[4096]; snprintf(tmp, sizeof tmp, "%s.tmp", argv[2]);
    int w = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0755); if (w < 0) return die("cannot write OUT");
    size_t put = 0, tot = boff + blen;
    while (put < tot) { ssize_t r = write(w, o + put, tot - put); if (r <= 0) { close(w); unlink(tmp); return die("write OUT"); } put += (size_t)r; }
    if (fsync(w) || close(w) || rename(tmp, argv[2])) { unlink(tmp); return die("finish OUT"); }
    printf("ndg_addneeded: %s -> %s (+DT_NEEDED %s; blob %#lx bytes at off %#lx vaddr %#lx)\n", argv[1], argv[2], name,
           (unsigned long)blen, (unsigned long)boff, (unsigned long)bvad);
    return 0;
}
