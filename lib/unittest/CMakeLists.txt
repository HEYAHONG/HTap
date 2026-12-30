add_executable(htap_unittest
    test_main.cpp
    test_support.cpp
    test_naming.cpp
    test_mac.cpp
    test_frame_stage.cpp
    test_api.cpp
)
target_include_directories(htap_unittest PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/..
)
target_link_libraries(htap_unittest PRIVATE HTap)
target_compile_features(htap_unittest PRIVATE cxx_std_11)
set_target_properties(htap_unittest PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}"
)

add_test(NAME htap_unittest_naming COMMAND htap_unittest naming)
add_test(NAME htap_unittest_mac COMMAND htap_unittest mac)
add_test(NAME htap_unittest_frame_stage COMMAND htap_unittest frame_stage)
add_test(NAME htap_unittest_api COMMAND htap_unittest api)

add_executable(htap_c_api_smoke test_c_api.c)
target_include_directories(htap_c_api_smoke PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/../include)
target_link_libraries(htap_c_api_smoke PRIVATE HTap)
set_target_properties(htap_c_api_smoke PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}"
)
add_test(NAME htap_c_api_smoke COMMAND htap_c_api_smoke)
