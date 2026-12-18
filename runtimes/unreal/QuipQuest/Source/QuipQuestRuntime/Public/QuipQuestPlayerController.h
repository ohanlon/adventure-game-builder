// QuipQuest Unreal adapter: turns raw mouse and key input into core input. NOT YET COMPILED (see QuipQuestGameMode.h).
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/PlayerController.h"

#include "QuipQuestPlayerController.generated.h"

UCLASS()
class QUIPQUESTRUNTIME_API AQuipQuestPlayerController : public APlayerController
{
    GENERATED_BODY()

public:
    AQuipQuestPlayerController();
    virtual void SetupInputComponent() override;

private:
    void OnLeftClick();
    void OnRightClick();
    void OnSkip();
    void OnRetry();
    void OnQuickSave();
    void OnQuickLoad();
    void OnDebug();
    void SendClick(bool bRight);
};
