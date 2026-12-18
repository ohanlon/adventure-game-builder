#include "QuipQuestPlayerController.h"

#include "Components/InputComponent.h"
#include "Engine/World.h"
#include "GameFramework/GameModeBase.h"
#include "InputCoreTypes.h"
#include "QuipQuestGameMode.h"
#include "QuipQuestHUD.h"

AQuipQuestPlayerController::AQuipQuestPlayerController()
{
    bShowMouseCursor = true;
}

void AQuipQuestPlayerController::SetupInputComponent()
{
    Super::SetupInputComponent();
    InputComponent->BindKey(EKeys::LeftMouseButton, IE_Pressed, this, &AQuipQuestPlayerController::OnLeftClick);
    InputComponent->BindKey(EKeys::RightMouseButton, IE_Pressed, this, &AQuipQuestPlayerController::OnRightClick);
    InputComponent->BindKey(EKeys::SpaceBar, IE_Pressed, this, &AQuipQuestPlayerController::OnSkip);
    InputComponent->BindKey(EKeys::R, IE_Pressed, this, &AQuipQuestPlayerController::OnRetry);
    InputComponent->BindKey(EKeys::F5, IE_Pressed, this, &AQuipQuestPlayerController::OnQuickSave);
    InputComponent->BindKey(EKeys::F9, IE_Pressed, this, &AQuipQuestPlayerController::OnQuickLoad);
    InputComponent->BindKey(EKeys::F1, IE_Pressed, this, &AQuipQuestPlayerController::OnDebug);
}

void AQuipQuestPlayerController::SendClick(bool bRight)
{
    AQuipQuestGameMode* GM = GetWorld() ? GetWorld()->GetAuthGameMode<AQuipQuestGameMode>() : nullptr;
    AQuipQuestHUD* Hud = Cast<AQuipQuestHUD>(GetHUD());
    float MX = 0.f, MY = 0.f;
    if (!GM || !Hud || !GetMousePosition(MX, MY)) return;
    int32 VX, VY;
    if (Hud->ToVirtual(MX, MY, VX, VY)) GM->SendPointer(VX, VY, bRight);
}

void AQuipQuestPlayerController::OnLeftClick() { SendClick(false); }
void AQuipQuestPlayerController::OnRightClick() { SendClick(true); }

#define QQ_GM() AQuipQuestGameMode* GM = GetWorld() ? GetWorld()->GetAuthGameMode<AQuipQuestGameMode>() : nullptr; if (!GM) return;
void AQuipQuestPlayerController::OnSkip() { QQ_GM(); GM->SendSkip(); }
void AQuipQuestPlayerController::OnRetry() { QQ_GM(); GM->SendRetry(); }
void AQuipQuestPlayerController::OnQuickSave() { QQ_GM(); GM->QuickSave(); }
void AQuipQuestPlayerController::OnQuickLoad() { QQ_GM(); GM->QuickLoad(); }
void AQuipQuestPlayerController::OnDebug() { if (AQuipQuestHUD* Hud = Cast<AQuipQuestHUD>(GetHUD())) Hud->bDebug = !Hud->bDebug; }
#undef QQ_GM
