/*
 * dpkg : command for Orix, based on dpkglib
 *
 *   dpkg -i package.deb    install a package
 *   dpkg -i -v package.deb the same, and prints each step
 *   dpkg -i -p package.deb the same with a progress bar, -p1 to -p6 : its type
 *   dpkg -r name           remove an installed package
 *   dpkg -l                list the installed packages
 *   dpkg -l -v             the same, with the descriptions
 */
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <dpkglib.h>
#include <pbar.h>

static const char *const errors[] = {
    "",
    "cannot open the package",
    "not an Orix package (ar)",
    "cannot create /tmp",
    "decompression error",
    "bad tar archive",
    "no bpm.tml in the package",
    "database error",
    "extraction error",
    "",
    "postinst not run",
    "package not installed",
    "no file list, reinstall it",
    "out of memory"
};

/* Indexed by the status : installed, half installed, half configured */
static const char status[] = "?iHF";

static struct dpkg_package pkg;

static int usage(void)
{
    printf("usage: dpkg -i [-v | -p[1-6]] file.deb\n"
           "       dpkg -r name\n"
           "       dpkg -l [-v]\n");
    return 1;
}

static int install(const char *file, unsigned char flags)
{
    unsigned char ret = dpkg_install(file, flags);

    if (ret == DPKG_OK) {
        printf("%s (%s) installed\n", dpkg_current.name, dpkg_current.version);
        return 0;
    }

    printf("dpkg: error: %s", errors[ret]);
    if (dpkg_detail)
        printf(" (%u)", dpkg_detail);
    printf("\n");
    return ret;
}

static int remove_package(const char *name)
{
    unsigned char ret = dpkg_remove(name, DPKG_VERBOSE);

    if (ret == DPKG_OK) {
        printf("%s (%s) removed\n", dpkg_current.name, dpkg_current.version);
        return 0;
    }
    printf("dpkg: error: %s\n", errors[ret]);
    return ret;
}

/* 40 columns : one line for the package, and one for the description if verbose.
 * The lines are sent with one write() : printf() sends small pieces, it is slower */
static int list(unsigned char verbose)
{
    static char line[96];
    unsigned char ret;
    unsigned char length;
    unsigned char empty = 1;

    for (ret = dpkg_first(&pkg); ret == DPKG_OK; ret = dpkg_next(&pkg)) {
        if (empty)
            printf("   Name             Version  Arch   Kb\n");
        empty = 0;
        length = sprintf(line, "i%c %-16.16s %-8.8s %-5.5s%4lu\n",
                         status[pkg.status & 3],
                         pkg.name, pkg.version, pkg.arch, (pkg.size + 1023) >> 10);
        if (verbose && pkg.description[0])
            length += sprintf(line + length, "   %.35s\n", pkg.description);
        write(1, line, length);
    }

    if (ret != DPKG_ERR_END) {
        printf("dpkg: error: %s\n", errors[ret]);
        return ret;
    }
    if (empty)
        printf("No packages installed\n");
    return 0;
}

/* -p : default bar of dpkglib, -p1 to -p6 : type of pbarlib */
static unsigned char pbar_option(const char *arg)
{
    if (arg[0] != '-' || arg[1] != 'p')
        return 0;
    if (arg[2] == '\0')
        return 1;
    if (arg[2] < '0' + PBAR_TYPE_SLIDE_EQUAL || arg[2] > '0' + PBAR_TYPE_SPEED || arg[3] != '\0')
        return 0;
    dpkg_pbar_type = arg[2] - '0';
    return 1;
}

static int run(int argc, char *argv[])
{
    if (argc == 3 && strcmp(argv[1], "-i") == 0)
        return install(argv[2], DPKG_VERBOSE);
    if (argc == 4 && strcmp(argv[1], "-i") == 0) {
        if (strcmp(argv[2], "-v") == 0)
            return install(argv[3], DPKG_VERBOSE | DPKG_STEPS);
        if (pbar_option(argv[2]))
            return install(argv[3], DPKG_PBAR);
    }
    if (argc == 3 && strcmp(argv[1], "-r") == 0)
        return remove_package(argv[2]);
    if (argc == 2 && strcmp(argv[1], "-l") == 0)
        return list(0);
    if (argc == 3 && strcmp(argv[1], "-l") == 0 && strcmp(argv[2], "-v") == 0)
        return list(1);
    return usage();
}

int main(int argc, char *argv[])
{
    int ret = dpkg_init();

    if (ret != DPKG_OK) {
        printf("dpkg: error: %s\n", errors[ret]);
        return ret;
    }
    ret = run(argc, argv);
    dpkg_end();
    return ret;
}
