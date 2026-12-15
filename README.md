# visual-stimulation-gui
a Matlab GUI for presenting and syncing visual stimulations using psychophysics toolbox.

Optional two-sensor PhenoSys JetBall recording is available for every stimulus.
Use **JetBall settings / preview** to assign sensors, then enable **Record JetBall**
before running. Movement and TTL request times are saved in the stimulus MAT-file.
See [JetBall setup, saved data and synchronization](docs/JetBall.md).

On the Windows setup, open MATLAB R2022a yourself and run `setupjetballpaths`
from this project folder. Configure your screens as usual, then run
`visualStimGUI`. The preparation script only selects this project and refreshes
its stimulus classes; it does not open the GUI or change screen preferences.
`startjetballgui` and `start-jetball-gui.cmd` remain optional immediate launchers.

In `VS_movie`, **loadMovie** selects multiple videos in one dialog and counts
`nVideos` automatically. [Movie metadata](docs/Movies.md) includes the full
file catalog and its mapping to every trial index.

![image](https://user-images.githubusercontent.com/103124812/178922857-4f865a87-b6ef-461f-ba44-96cbce6146d7.png)
