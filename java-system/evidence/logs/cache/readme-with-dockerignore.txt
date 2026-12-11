#0 building with "desktop-linux" instance using docker driver

#1 [internal] load build definition from Dockerfile.naive
#1 transferring dockerfile: 594B done
#1 DONE 0.0s

#2 [internal] load metadata for docker.io/library/maven:3.9.11-eclipse-temurin-21
#2 DONE 0.0s

#3 [1/4] FROM docker.io/library/maven:3.9.11-eclipse-temurin-21@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237
#3 resolve docker.io/library/maven:3.9.11-eclipse-temurin-21@sha256:6fdc855a6ed81d288ca7ca37ac6ff5e9308b612485c0801d70b25a858c83d237 0.0s done
#3 DONE 0.0s

#4 [internal] load build context
#4 transferring context:
#4 transferring context: 11.63kB 0.0s done
#4 DONE 0.0s

#5 [2/4] WORKDIR /app
#5 CACHED

#6 [3/4] COPY . .
#6 CACHED

#7 [4/4] RUN mvn -B install -DskipTests -pl demo-rest -am
#7 CACHED

#8 exporting to image
#8 exporting layers done
#8 exporting manifest sha256:69f3f8c73b8dd8ceb17562350f76e38b5244d9c3c40a469a93eef3d69eb4fd32 done
#8 exporting config sha256:bd40c36c246f6a0b9d37aec4ddf032e09d6c7eaff8ddbdb80dc2bd605b5612fb done
#8 exporting attestation manifest sha256:45c721f12f3c499e8258be2583dde92e3b527cb1c200c845513c650f6c45b535 0.0s done
#8 exporting manifest list sha256:c08c51ac215878220169d8df555889ec1015f2f9633cabbbc9582edcf0a6b940
#8 exporting manifest list sha256:c08c51ac215878220169d8df555889ec1015f2f9633cabbbc9582edcf0a6b940 0.0s done
#8 naming to docker.io/books/demo-rest:readme-test done
#8 unpacking to docker.io/books/demo-rest:readme-test 0.0s done
#8 DONE 0.2s
