using UnrealBuildTool;

public class QuipQuestRuntime : ModuleRules
{
    public QuipQuestRuntime(ReadOnlyTargetRules Target) : base(Target)
    {
        PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
        CppStandard = CppStandardVersion.Cpp17;
        PublicDependencyModuleNames.AddRange(new string[] { "Core", "CoreUObject", "Engine", "InputCore", "QuipQuestCore" });
        PrivateDependencyModuleNames.AddRange(new string[] { "ImageWrapper" });
    }
}
