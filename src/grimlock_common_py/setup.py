from setuptools import setup

package_name = 'grimlock_common_py'

setup(
    name=package_name,
    version='0.1.0',
    packages=[package_name],
    data_files=[
        ('share/ament_index/resource_index/packages', ['resource/' + package_name]),
        ('share/' + package_name, ['package.xml']),
    ],
    install_requires=['setuptools'],
    maintainer='Grimlock Maintainers',
    maintainer_email='maintainers@example.com',
    description='Shared Python math functions for Grimlock.',
    license='TODO',
    tests_require=['pytest'],
)
