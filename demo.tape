# vhs demo.tape  ->  demo.gif
# Records a short walkthrough. Run AFTER `make all-up` and with
# `make app-port` forwarding in another terminal. Tweak to taste.
Output demo.gif

Set FontSize 18
Set Width 1200
Set Height 720
Set Padding 18

Type "kubectl get pods -o wide" Enter
Sleep 3s

Type "kubectl get nodes --show-labels | grep inference" Enter
Sleep 2s

Type "curl -s localhost:8000/health" Enter
Sleep 2s

Type "./scripts/predict.sh 'i absolutely love this'" Enter
Sleep 2s

Type "./scripts/predict.sh 'this is the worst, awful'" Enter
Sleep 3s
