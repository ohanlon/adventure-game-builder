// Plain .NET host for the conformance suite:
//   dotnet run --project runtimes/dotnet/Conformance -- [--root <repo>] [--case <name>] [--update]
using System;
using QuipQuest;

static class Program
{
    static int Main(string[] args)
    {
        string root = ".", only = "";
        bool update = false;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i] == "--root") root = args[++i];
            else if (args[i] == "--case") only = args[++i];
            else if (args[i] == "--update") update = true;
        }
        return ConformanceSuite.Run(root, only, update, Console.WriteLine) > 0 ? 1 : 0;
    }
}
