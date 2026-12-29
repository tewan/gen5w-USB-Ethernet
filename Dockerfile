FROM ubuntu:24.04
COPY build/setup.sh /setup.sh
RUN bash /setup.sh
CMD ["bash", "/src/build.sh"]
