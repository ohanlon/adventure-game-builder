// Batch-mode entry points, so the conformance suite can run inside Unity itself:
//   Unity -batchmode -nographics -quit -projectPath <project> -executeMethod QuipQuest.Unity.Editor.Commands.RunConformance -quipquestRoot <repo>
using System;
using System.Text;
using UnityEditor;
using UnityEngine;

namespace QuipQuest.Unity.Editor
{
    public static class Commands
    {
        // Testing aid: Unity -projectPath <project> -quipquestGame <folder> -quipquestShot <png>   (windowed; needs a graphics device)
        // opens a scene with the player, enters play mode, saves a screenshot and exits.
        [InitializeOnLoadMethod]
        static void AutoShot()
        {
            var a = Environment.GetCommandLineArgs();
            if (Array.IndexOf(a, "-quipquestShot") < 0 || EditorApplication.isPlayingOrWillChangePlaymode) return;
            EditorApplication.delayCall += Screenshot;
        }

        static void Screenshot()
        {
            string game = "", shot = "";
            var args = Environment.GetCommandLineArgs();
            for (int i = 0; i < args.Length - 1; i++)
            {
                if (args[i] == "-quipquestGame") game = args[i + 1];
                if (args[i] == "-quipquestShot") shot = args[i + 1];
            }
            UnityEditor.SceneManagement.EditorSceneManager.NewScene(UnityEditor.SceneManagement.NewSceneSetup.DefaultGameObjects);
            var go = new GameObject("QuipQuest");
            var p = go.AddComponent<QuipQuest.Unity.QuipQuestPlayer>();
            p.gameFolder = game;
            p.screenshotPath = shot;
            EditorApplication.EnterPlaymode();
        }

        public static void RunConformance()
        {
            string root = ".";
            var args = Environment.GetCommandLineArgs();
            for (int i = 0; i < args.Length - 1; i++) if (args[i] == "-quipquestRoot") root = args[i + 1];
            var log = new StringBuilder();
            int failed;
            try
            {
                failed = ConformanceSuite.Run(root, "", false, line => { log.AppendLine(line); Debug.Log("[conformance] " + line); });
            }
            catch (Exception e)
            {
                Debug.LogError("[conformance] exception: " + e);
                EditorApplication.Exit(2);
                return;
            }
            Debug.Log("[conformance] RESULT failed=" + failed + " runtime=" + Environment.Version);
            EditorApplication.Exit(failed > 0 ? 1 : 0);
        }
    }
}
