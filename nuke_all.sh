#Nuke everything (only if you're sure nothing else matters right now)
docker ps -aq | xargs -r docker stop
docker ps -aq | xargs -r docker rm
docker ps -a          # should now be empty


cd ~/docker-demo
docker rm -f t-flask t-express t-go t-react 2>/dev/null
docker system prune -f          # removes dangling images/networks, NOT volumes or running containers
docker ps -a                     # confirm clean state for whichever option you chose