FROM tensorflow/serving:2.16.1

ENV MODEL_NAME=my_model
COPY ./saved_model /models/${MODEL_NAME}

EXPOSE 8501
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -f http://localhost:8501/v1/models/${MODEL_NAME} || exit 1
