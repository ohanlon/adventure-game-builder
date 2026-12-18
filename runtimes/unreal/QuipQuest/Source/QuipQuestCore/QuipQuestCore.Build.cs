// Engine-neutral C++17 core. These sources are also built stand-alone by runtimes/unreal/conformance/build.bat,
// so nothing in this module may include an Unreal header except QuipQuestCoreModule.cpp.
using UnrealBuildTool;

public class QuipQuestCore : ModuleRules
{
    public QuipQuestCore(ReadOnlyTargetRules Target) : base(Target)
    {
        PCHUsage = PCHUsageMode.NoPCHs;          // the core is plain standard C++; no engine precompiled header
        CppStandard = CppStandardVersion.Cpp17;
        bEnableExceptions = false;
        bUseRTTI = false;
        PublicDependencyModuleNames.AddRange(new string[] { "Core" });
        PublicIncludePaths.Add(ModuleDirectory);
    }
}
